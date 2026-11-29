import ipaddress
import socket


def list_ips():
    seen = set()
    out = []
    try:
        infos = socket.getaddrinfo(socket.gethostname(), None)
    except OSError:
        infos = []
    for info in infos:
        raw = info[4][0]
        if not _ok(raw) or raw in seen:
            continue
        seen.add(raw)
        out.append(raw)
    if not out:
        fallback = _fallback()
        if fallback and _ok(fallback):
            out.append(fallback)
    out.sort(key=lambda item: (ipaddress.ip_address(item).version != 4, item))
    return out


def valid(raw):
    return _ok(raw)


def _ok(raw):
    try:
        addr = ipaddress.ip_address(raw)
    except ValueError:
        return False
    if addr.is_loopback or addr.is_link_local or addr.is_multicast or addr.is_unspecified:
        return False
    if _tailscale(addr):
        return False
    return addr.is_private


def _tailscale(addr):
    if addr.version == 4:
        packed = addr.packed
        return packed[0] == 100 and 64 <= packed[1] <= 127
    text = str(addr).lower()
    return text.startswith("fd7a:115c:a1e0:")


def _fallback():
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        sock.connect(("8.8.8.8", 53))
        return sock.getsockname()[0]
    except OSError:
        return ""
    finally:
        sock.close()
