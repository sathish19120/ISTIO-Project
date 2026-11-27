"""Synthetic release gate. Read-only requests; prints JSON and exits nonzero on failure."""
import argparse
from collections import Counter
import json
import math
import time
import uuid
from urllib.request import Request, urlopen
from urllib.error import HTTPError, URLError

def assess(samples, max_error_rate, max_p95_ms):
    errors = sum(not s['ok'] for s in samples)
    durations = sorted(s['elapsed_ms'] for s in samples)
    p95 = durations[max(0, math.ceil(.95*len(durations))-1)]
    error_rate = errors/len(samples)
    return dict(passed=error_rate <= max_error_rate and p95 <= max_p95_ms,
                requests=len(samples), errors=errors, error_rate=error_rate,
                p95_ms=p95, versions=dict(Counter(s.get('version','unknown') for s in samples)),
                samples=samples)

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--url',default='http://storefront:8080/api/pay')
    p.add_argument('--requests',type=int,default=30)
    p.add_argument('--expect-version',choices=['any','v1','v2'],default='any')
    p.add_argument('--expect-revision',default='')
    p.add_argument('--canary',action='store_true')
    p.add_argument('--max-error-rate',type=float,default=0)
    p.add_argument('--max-p95-ms',type=float,default=1000)
    a=p.parse_args()
    if not 1<=a.requests<=500:p.error('requests must be between 1 and 500')
    samples=[]
    for _ in range(a.requests):
        headers={'x-request-id':str(uuid.uuid4())}
        if a.canary:headers['x-canary']='yes'
        start=time.monotonic(); body={}; status=0
        try:
            with urlopen(Request(a.url,headers=headers),timeout=8) as response:
                status=response.status; body=json.loads(response.read())
        except HTTPError as exc:
            status=exc.code
            try:body=json.loads(exc.read())
            except (ValueError,UnicodeError):pass
        except (URLError,TimeoutError,OSError,ValueError):pass
        elapsed=round((time.monotonic()-start)*1000,2)
        ok=(status==200 and body.get('version') in ('v1','v2'))
        if a.expect_version!='any':ok=ok and body.get('version')==a.expect_version
        if a.expect_revision:ok=ok and body.get('revision')==a.expect_revision
        samples.append(dict(status=status,version=body.get('version','unknown'),
                            revision=body.get('revision'),elapsed_ms=elapsed,ok=bool(ok),
                            request_id=body.get('request_id')))
    result=assess(samples,a.max_error_rate,a.max_p95_ms)
    print(json.dumps(result))
    return 0 if result['passed'] else 1
if __name__=='__main__':raise SystemExit(main())
