# SPDX-License-Identifier: MIT
# Copyright (c) 2026 BoyOta2810. See LICENSE.MIT in this folder.
"""CUPS backend that hands print jobs to a printer shared by a Windows PC, over the Windows print protocol (MS-RPRN).

macOS's own smb backend cannot label a job, so Windows takes it as RAW, and "v4" Windows printer drivers silently drop RAW jobs.
This one labels it XPS_PASS, as Microsoft advises:
https://learn.microsoft.com/en-us/previous-versions/troubleshoot/windows/win32/v4-print-driver-raw-mode-pcl-postscript

Device URI: winspool://host/share?datatype=XPS_PASS
CUPS passes the login in AUTH_USERNAME and AUTH_PASSWORD; nothing is stored or logged here."""
import os, signal, socket, struct, sys, time
from urllib.parse import urlsplit, unquote, parse_qs
from impacket.dcerpc.v5 import transport, rprn, rpcrt
from impacket.dcerpc.v5.dtypes import DWORD, LPWSTR, NULL
from impacket.dcerpc.v5.ndr import NDRCALL, NDRSTRUCT, NDRPOINTER, NDRUNION
from impacket.smbconnection import SessionError

OK, FAILED, AUTH_REQUIRED = 0, 1, 2
PRINTER_USE = 0x8
PORT = int(os.environ.get('WINSPOOL_TEST_PORT', 445))

class EnumJobs(NDRCALL):
    opnum = 4
    structure = (('hPrinter', rprn.PRINTER_HANDLE), ('FirstJob', DWORD), ('NoJobs', DWORD), ('Level', DWORD),
                 ('pJob', rprn.PBYTE_ARRAY), ('cbBuf', DWORD))
class EnumJobsResponse(NDRCALL):
    structure = (('pJob', rprn.PBYTE_ARRAY), ('pcbNeeded', DWORD), ('pcReturned', DWORD), ('ErrorCode', DWORD))
class DOC_INFO_1(NDRSTRUCT):
    structure = (('pDocName', LPWSTR), ('pOutputFile', LPWSTR), ('pDatatype', LPWSTR))
class PDOC_INFO_1(NDRPOINTER):
    referent = (('Data', DOC_INFO_1),)
class DOC_UNION(NDRUNION):
    commonHdr = (('tag', DWORD),)
    union = {1: ('pDocInfo1', PDOC_INFO_1)}
class DOC_CONTAINER(NDRSTRUCT):
    structure = (('Level', DWORD), ('DocInfo', DOC_UNION))
class StartDoc(NDRCALL):
    opnum = 17
    structure = (('hPrinter', rprn.PRINTER_HANDLE), ('pDocInfoContainer', DOC_CONTAINER))
class StartDocResponse(NDRCALL):
    structure = (('pJobId', DWORD), ('ErrorCode', DWORD))
class HandleCall(NDRCALL):
    structure = (('hPrinter', rprn.PRINTER_HANDLE),)
class ErrResponse(NDRCALL):
    structure = (('ErrorCode', DWORD),)
class StartPage(HandleCall): opnum = 18
class StartPageResponse(ErrResponse): pass
class EndPage(HandleCall): opnum = 20
class EndPageResponse(ErrResponse): pass
class EndDoc(HandleCall): opnum = 23
class EndDocResponse(ErrResponse): pass
for c in (EnumJobs, StartDoc, StartPage, EndPage, EndDoc):
    c.__module__ = __name__

def wstr(b, off):
    if not off: return ''
    e = off
    while b[e:e+2] not in (b'\0\0', b''): e += 2
    return b[off:e].decode('utf-16le', 'replace')

def call(d, req):
    return d.request(req, checkError=False)

def buffered(d, make):
    n = 8192
    while True:
        r = call(d, make([b'\0'] * n, n))
        if r['ErrorCode'] == 122 and r['pcbNeeded'] > n: n = r['pcbNeeded']; continue
        return b''.join(r['pJob']), r

def get_jobs(d, h):
    def mk(buf, n):
        q = EnumJobs(); q['hPrinter'] = h; q['FirstJob'] = 0; q['NoJobs'] = 50; q['Level'] = 2; q['pJob'] = buf if buf else NULL; q['cbBuf'] = n; return q
    b, r = buffered(d, mk); res = []
    if r['ErrorCode']: raise Exception('EnumJobs error %d' % r['ErrorCode'])
    for i in range(r['pcReturned'] if b else 0):
        v = struct.unpack('<20I', b[i*104:i*104+80]); pp = struct.unpack('<I', b[i*104+100:i*104+104])[0]
        res.append(dict(id=v[0], machine=wstr(b, v[2]), user=wstr(b, v[3]), doc=wstr(b, v[4]), datatype=wstr(b, v[6]), text=wstr(b, v[11]),
                        status=v[13], pages=v[18], size=v[19], printed=pp))
    return res

def log(level, text):
    sys.stderr.write('%s: %s\n' % (level, text)); sys.stderr.flush()

def write(d, h, chunk):
    """RpcWritePrinter, packed by hand because impacket's array type is slow for whole pages."""
    pad = b'\0' * (-len(chunk) % 4)
    d.call(19, bytes(h) + struct.pack('<I', len(chunk)) + chunk + pad + struct.pack('<I', len(chunk)))
    written, err = struct.unpack('<II', d.recv()[:8])
    if err or written != len(chunk): raise IOError('Windows stopped taking data (error %d)' % err)

def simple(d, cls, h):
    q = cls(); q['hPrinter'] = h; return call(d, q)['ErrorCode']

def start_doc(d, h, title, datatype):
    q = StartDoc(); q['hPrinter'] = h; q['pDocInfoContainer']['Level'] = 1; q['pDocInfoContainer']['DocInfo']['tag'] = 1
    i = q['pDocInfoContainer']['DocInfo']['pDocInfo1']
    i['pDocName'] = title + '\0'; i['pOutputFile'] = NULL; i['pDatatype'] = datatype + '\0'
    r = call(d, q)
    if r['ErrorCode']: raise IOError('Windows did not accept the job (error %d)' % r['ErrorCode'])
    return r['pJobId']

def connect(host, share, user, password):
    domain, _, name = user.rpartition('\\')
    t = transport.DCERPCTransportFactory(r'ncacn_np:%s[\pipe\spoolss]' % host)
    t.set_credentials(name, password, domain); t.set_dport(PORT); t.set_connect_timeout(15)
    d = t.get_dce_rpc(); d.set_auth_type(rpcrt.RPC_C_AUTHN_WINNT); d.set_auth_level(rpcrt.RPC_C_AUTHN_LEVEL_PKT_PRIVACY)
    d.connect(); d.bind(rprn.MSRPC_UUID_RPRN)
    return d, rprn.hRpcOpenPrinter(d, '\\\\%s\\%s\0' % (host, share), accessRequired=PRINTER_USE)['pHandle']

def wait_for(host):
    told = False
    while True:
        try: socket.create_connection((host, PORT), 10).close(); break
        except OSError as e:
            if not told: log('STATE', '+offline-report'); log('INFO', 'Waiting for %s to be switched on and on the network...' % host); told = True
            log('DEBUG', 'connect: %s' % e); time.sleep(10)
    if told: log('STATE', '-offline-report')

def need_login(why):
    log('DEBUG', why); log('ATTR', 'auth-info-required=username,password'); log('ERROR', 'The Windows user name and password are needed.')
    return AUTH_REQUIRED

def follow(d, h, jid, limit=180):
    """Waits until Windows has finished with the job, passing on paper and ink problems."""
    end = time.time() + limit; last = ''
    while time.time() < end:
        mine = [j for j in get_jobs(d, h) if j['id'] == jid]
        if not mine: return
        st = mine[0]['status']
        msg = ('Out of paper' if st & 0x40 else 'The printer is offline' if st & 0x20 else 'The printer needs attention' if st & 0x602 else 'Printing')
        if msg != last: log('INFO', msg); last = msg
        time.sleep(1)

def main(argv):
    if len(argv) == 1:
        print('network winspool "Unknown" "Windows shared printer (XPS_PASS)"'); return OK
    if len(argv) not in (6, 7):
        sys.stderr.write('Usage: winspool job-id user title copies options [file]\n'); return FAILED
    uri = urlsplit(os.environ.get('DEVICE_URI') or argv[0]); share = unquote(uri.path.strip('/'))
    datatype = parse_qs(uri.query).get('datatype', ['XPS_PASS'])[0]
    user, password = os.environ.get('AUTH_USERNAME'), os.environ.get('AUTH_PASSWORD')
    if not user or password is None: return need_login('no login passed by CUPS')
    if len(argv) == 7:
        with open(argv[6], 'rb') as f: data = f.read()
        copies = max(1, int(argv[4]))
    else: data = sys.stdin.buffer.read(); copies = 1        # whole job first, so Windows never gets half a page
    if not data: log('ERROR', 'The page came out empty from the driver.'); return FAILED
    log('STATE', '+connecting-to-device'); log('INFO', 'Connecting to %s...' % uri.hostname); wait_for(uri.hostname)
    try: d, h = connect(uri.hostname, share, user, password)
    except SessionError as e:
        # logon failure, wrong password, account restriction, expired, disabled, locked
        if e.getErrorCode() in (0xc000006d, 0xc000006a, 0xc000006e, 0xc0000071, 0xc0000072, 0xc0000234, 0xc0000022): return need_login('login refused: %s' % e)
        raise
    log('STATE', '-connecting-to-device')
    for _ in range(copies):
        jid = start_doc(d, h, argv[3] or 'Mac document', datatype); log('INFO', 'Sending to %s...' % uri.hostname)
        try:
            simple(d, StartPage, h)
            for k in range(0, len(data), 32768): write(d, h, data[k:k + 32768])
            simple(d, EndPage, h)
        finally: err = simple(d, EndDoc, h)
        if err: raise IOError('Windows could not finish the job (error %d)' % err)
        log('DEBUG', 'sent %d bytes as %s, Windows job %d' % (len(data), datatype, jid))
        try: follow(d, h, jid)
        except Exception as e: log('DEBUG', 'stopped following the job: %s' % e)    # already delivered; do not print it twice
    rprn.hRpcClosePrinter(d, h); return OK

if __name__ == '__main__':
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(OK))
    try: code = main(sys.argv)
    except Exception as e: log('ERROR', 'Printing through Windows failed: %s' % e); code = FAILED
    sys.exit(code)
