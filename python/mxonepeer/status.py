import ipaddress
import json


def document(hostname, dns_name, ips, backend_state, runtime="", local_ips=None):
    ordered = _order_ips(ips)
    dns = dns_name[0:-1] if dns_name.endswith(".") else dns_name
    locals_ordered = _order_ips(local_ips or [])
    result = {
        "hostname": hostname,
        "dnsName": dns,
        "tailscaleIPs": ordered,
        "localIPs": locals_ordered,
        "online": backend_state == "Running" and len(ordered) > 0,
        "backendState": backend_state,
    }
    if runtime:
        result["runtime"] = runtime
    return result


def dumps(hostname, dns_name, ips, backend_state, runtime="", local_ips=None):
    return json.dumps(
        document(
            hostname,
            dns_name,
            ips,
            backend_state,
            runtime=runtime,
            local_ips=local_ips,
        ),
        ensure_ascii=False,
    ).encode("utf-8")


def _order_ips(ips):
    v4 = []
    v6 = []
    for raw in ips:
        try:
            addr = ipaddress.ip_address(raw)
        except ValueError:
            continue
        if addr.version == 4:
            v4.append(str(addr))
        else:
            v6.append(str(addr))
    return v4 + v6
