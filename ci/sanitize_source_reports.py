"""Archive finding metadata rather than source snippets or matched secret values."""
import argparse
import json
from pathlib import Path

def redact(kind, report):
    if kind=='semgrep':
        findings=[]
        for item in report.get('results',[]):
            extra=item.get('extra',{})
            findings.append(dict(rule=item.get('check_id'),path=item.get('path'),
                                 start_line=item.get('start',{}).get('line'),
                                 end_line=item.get('end',{}).get('line'),
                                 severity=extra.get('severity'),message=extra.get('message')))
        return dict(schema='meshshop-sast-metadata-v1',findings=findings,error_count=len(report.get('errors',[])))
    targets=[]
    for result in report.get('Results',[]):
        findings=[]
        for item in result.get('Secrets',[]):
            findings.append({key:item.get(key) for key in ('RuleID','Category','Severity','Title','StartLine','EndLine')})
        if findings:targets.append(dict(target=result.get('Target'),findings=findings))
    return dict(schema='meshshop-secret-metadata-v1',targets=targets)

def main():
    p=argparse.ArgumentParser();p.add_argument('--kind',choices=['semgrep','secret'],required=True)
    p.add_argument('--input',required=True);p.add_argument('--output',required=True);a=p.parse_args()
    source=Path(a.input)
    try:
        result=redact(a.kind,json.loads(source.read_text(encoding='utf-8-sig')))
        Path(a.output).write_text(json.dumps(result,indent=2),encoding='utf-8')
    finally:source.unlink(missing_ok=True)
if __name__=='__main__':main()
