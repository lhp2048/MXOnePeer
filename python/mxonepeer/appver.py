from datetime import datetime

# Build scripts may rewrite this line to a fixed stamp.
STAMP = ""


def format_time(moment=None):
    n = moment or datetime.now()
    return "%d.%d%02d.%02d%02d" % (n.year % 100, n.month, n.day, n.hour, n.minute)


def current():
    if STAMP:
        return STAMP
    return format_time()
