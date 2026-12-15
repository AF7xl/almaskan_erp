"""Private server-side file inspection candidate for M18.

Not an upload endpoint. No direct access to hosted data or external scanner.
A future quarantine worker must download the immutable object, call inspect(),
and promote exactly the same bytes only after a clean result. Failure is closed.
"""
import hashlib
import socket
import struct
import zlib
from dataclasses import dataclass

MAX_ATTACHMENT = 6 * 1024 * 1024
MAX_ASSET = 2 * 1024 * 1024

@dataclass(frozen=True)
class Inspection:
    decision: str
    sha256: str
    size: int
    reason: str

def dimensions_ok(w, h):
    return 0 < w <= 8192 and 0 < h <= 8192 and w*h <= 16_000_000

def png_ok(data):
    if not data.startswith(b"\x89PNG\r\n\x1a\n"):
        return False
    cursor = 8
    seen_header = seen_data = False
    while cursor + 12 <= len(data):
        size = int.from_bytes(data[cursor:cursor+4], "big")
        end = cursor + size + 12
        if end > len(data):
            return False
        kind = data[cursor+4:cursor+8]
        payload = data[cursor+8:end-4]
        if zlib.crc32(kind+payload) != int.from_bytes(data[end-4:end], "big"):
            return False
        if not seen_header:
            if kind != b"IHDR" or size != 13:
                return False
            w,h = struct.unpack(">II",payload[:8])
            if not dimensions_ok(w,h):
                return False
            seen_header = True
        elif kind == b"IHDR" or kind in (b"acTL",b"fcTL",b"fdAT"):
            return False
        if kind == b"IDAT" and size:
            seen_data = True
        if kind == b"IEND":
            return seen_header and seen_data and size == 0 and end == len(data)
        cursor = end
    return False

def jpeg_ok(data):
    if not data.startswith(b"\xff\xd8\xff") or not data.endswith(b"\xff\xd9"):
        return False
    i=2
    # Find a bounded frame before the compressed scan. Not a full image decoder.
    while i+4 <= len(data):
        if data[i]!=255:
            return False
        while i<len(data) and data[i]==255:
            i+=1
        if i>=len(data):
            return False
        marker=data[i]; i+=1
        if marker in (0xda,0xd9,0x00) or i+2>len(data):
            return False
        size=int.from_bytes(data[i:i+2],"big")
        if size<2 or i+size>len(data):
            return False
        if marker in (0xc0,0xc1,0xc2):
            return size>=8 and dimensions_ok(int.from_bytes(data[i+5:i+7],"big"),int.from_bytes(data[i+3:i+5],"big"))
        i+=size
    return False

def format_ok(data,extension,asset=False):
    if not data or len(data)>(MAX_ASSET if asset else MAX_ATTACHMENT):
        return False
    if asset and extension!="png":
        return False
    if extension=="png":
        return png_ok(data)
    if extension in ("jpg","jpeg"):
        return jpeg_ok(data)
    if extension=="pdf":
        return data.startswith(b"%PDF-") and data.rstrip(b"\x00\t\r\n ").endswith(b"%%EOF")
    return False

def scan_clamd(data,socket_path,timeout=10):
    """ClamAV INSTREAM over a private Unix socket; no network upload.
    No daemon or scanner errors ever return a clean decision.
    """
    if not socket_path or not data or len(data)>MAX_ATTACHMENT:
        return "unavailable"
    try:
        with socket.socket(socket.AF_UNIX,socket.SOCK_STREAM) as sock:
            sock.settimeout(timeout)
            sock.connect(socket_path)
            sock.sendall(b"zINSTREAM\x00")
            for i in range(0,len(data),65536):
                chunk=data[i:i+65536]
                sock.sendall(struct.pack(">I",len(chunk))+chunk)
            sock.sendall(b"\x00\x00\x00\x00")
            response=bytearray()
            while len(response)<4096:
                part=sock.recv(4096-len(response))
                if not part:
                    break
                response.extend(part)
                if b"\x00" in response:
                    break
            if response==b"stream: OK\x00":
                return "clean"
            if response.startswith(b"stream: ") and response.endswith(b" FOUND\x00"):
                return "infected"
            return "unavailable"
    except (OSError,ValueError,OverflowError):
        return "unavailable"

def inspect(data,extension,scanner,asset=False):
    """Bind the verdict to the bytes, never to client-supplied MIME or a URL."""
    if not isinstance(data,bytes):
        raise TypeError("Immutable bytes required")
    digest=hashlib.sha256(data).hexdigest()
    if not format_ok(data,extension,asset):
        return Inspection("rejected",digest,len(data),"invalid_format")
    try:
        verdict=scanner(data)
    except Exception:
        verdict="unavailable"
    if verdict=="clean":
        return Inspection("clean",digest,len(data),"scanner_clean")
    if verdict=="infected":
        return Inspection("rejected",digest,len(data),"scanner_detected")
    return Inspection("quarantined",digest,len(data),"scanner_unavailable")
