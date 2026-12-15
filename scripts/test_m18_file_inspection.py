import hashlib
import socket
import struct
import tempfile
import threading
import unittest
import zlib
from pathlib import Path
from m18_file_inspection import inspect, scan_clamd, MAX_ATTACHMENT

def chunk(kind,body):
    return struct.pack(">I",len(body))+kind+body+struct.pack(">I",zlib.crc32(kind+body))

def png(w=1,h=1):
    return b"\x89PNG\r\n\x1a\n"+chunk(b"IHDR",struct.pack(">IIBBBBB",w,h,8,2,0,0,0))+chunk(b"IDAT",zlib.compress(b"\x00\x00\x00\x00"))+chunk(b"IEND",b"")

class FileInspectionTests(unittest.TestCase):
    def test_valid_bytes_and_exact_hash(self):
        data=png()
        outcome=inspect(data,"png",lambda actual:"clean" if actual==data else "infected",asset=True)
        self.assertEqual(outcome.decision,"clean")
        self.assertEqual(outcome.sha256,hashlib.sha256(data).hexdigest())
        self.assertEqual(outcome.size,len(data))

    def test_bad_format_rejected_before_scanner(self):
        def unexpected(_):
            self.fail("Rejected file must not reach scanner")
        for data,ext,asset in [
            (b"bad","png",False),(png()[:-1],"png",False),
            (png()+b"trailing payload","png",False),(png(9000,1),"png",False),
            (png(5000,5000),"png",False),(png(),"pdf",False),
            (b"%PDF-1.7","pdf",False),(b"%PDF-1.7\n%%EOF","pdf",True),
            (b"x"*(MAX_ATTACHMENT+1),"pdf",False),
        ]:
            with self.subTest(ext=ext,size=len(data)):
                self.assertEqual(inspect(data,ext,unexpected,asset).decision,"rejected")

    def test_scanner_failures_never_allow_promotion(self):
        for verdict in ["unavailable",None,True,"OK","error"]:
            self.assertEqual(inspect(png(),"png",lambda _:verdict).decision,"quarantined")
        self.assertEqual(inspect(png(),"png",lambda _:"infected").decision,"rejected")
        def outage(_):
            raise OSError("synthetic outage")
        self.assertEqual(inspect(png(),"png",outage).decision,"quarantined")

    @unittest.skipUnless(hasattr(socket,"AF_UNIX"),"Unix scanner socket required")
    def test_private_socket_streaming_and_reply(self):
        # A protocol fixture, not an actual malware scanner.
        data=png()
        for response,expected in [(b"stream: OK\x00","clean"),(b"stream: Fixture FOUND\x00","infected"),(b"stream: ERROR\x00","unavailable"),(b"stream: OK","unavailable")]:
            with tempfile.TemporaryDirectory() as folder:
                path=str(Path(folder)/"scan.sock")
                with socket.socket(socket.AF_UNIX,socket.SOCK_STREAM) as server:
                    server.bind(path)
                    server.listen(1)
                    received=[]
                    def worker():
                        with server.accept()[0] as conn:
                            conn.settimeout(2)
                            def exact(n):
                                result=b""
                                while len(result)<n:
                                    part=conn.recv(n-len(result))
                                    if not part:
                                        raise EOFError()
                                    result+=part
                                return result
                            received.append(exact(10))
                            payload=b""
                            while True:
                                n=struct.unpack(">I",exact(4))[0]
                                if n==0:
                                    break
                                payload+=exact(n)
                            received.append(payload)
                            conn.sendall(response)
                    t=threading.Thread(target=worker,daemon=True)
                    t.start()
                    self.assertEqual(scan_clamd(data,path,timeout=2),expected)
                    t.join(3)
                    self.assertFalse(t.is_alive())
                    self.assertEqual(received,[b"zINSTREAM\x00",data])
        self.assertEqual(scan_clamd(data,"/nonexistent/erp-scanner.sock",timeout=1),"unavailable")

if __name__=="__main__":
    unittest.main()
