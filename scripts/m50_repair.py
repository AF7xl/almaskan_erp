"""Fail-closed QA-only repair recipes. No provider calls, no deployment."""
import argparse
import hashlib
import json
from pathlib import Path

PDF = 'test/einvoice_credit_workspace_test.dart'
JOURNEY = 'integration_test/m49_customer_browser_test.dart'
DRAFT = 'draft PDF produces real PDF bytes'
VERIFIED = 'verified credit PDF needs reconciled immutable document'
STATEMENT = 'Outstanding invoice statement'
CASES = ('draft-pdf-timeout', 'verified-pdf-timeout', 'statement-selector')
BLOBS = {PDF: '61411304f9594fc4cbdc191145d724797c414d13',
         JOURNEY: '0ca23b05544b5b378853a3f238a768578fb8619e'}


def blob(data):
    return hashlib.sha1(b'blob '+str(len(data)).encode()+b'\0'+data).hexdigest()


def classify(component, journey):
    result = []
    for label, case in [(DRAFT, CASES[0]), (VERIFIED, CASES[1])]:
        lines = component.splitlines()
        if any(label in line and '(failed)' in line and
               'TimeoutException after 0:00:30' in '\n'.join(lines[i+1:i+6])
               for i, line in enumerate(lines)):
            result.append(case)
    if '"Outstanding invoice statement": []>' in journey and 'Found 0 widgets' in journey:
        result.append(CASES[2])
    return result


def replace_once(text, old, new):
    if text.count(old) != 1:
        raise ValueError('Recipe no longer matches source')
    return text.replace(old, new, 1)


def repair(root, cases, target):
    # Require every expected failure for the specific file and its reviewed blob.
    p = root / (PDF if target == 'pdf' else JOURNEY)
    expected = CASES[:2] if target == 'pdf' else CASES[2:]
    if not all(c in cases for c in expected) or blob(p.read_bytes()) != BLOBS[str(p.relative_to(root))]:
        raise ValueError('Unrecognized failure or changed source; manual review required')
    s = p.read_text()
    if target == 'pdf':
        s = replace_once(s, "test('"+DRAFT+"',() async{",
                         "testWidgets('"+DRAFT+"',(tester) async{")
        s = replace_once(s, "await buildCreditPreviewPdf(original,creditPreview(original,200000)!,'Synthetic reduction');",
                         "await tester.runAsync(()=>buildCreditPreviewPdf(original,creditPreview(original,200000)!,'Synthetic reduction'));")
        s = replace_once(s, "test('"+VERIFIED+"',()async{",
                         "testWidgets('"+VERIFIED+"',(tester) async{")
        s = replace_once(s, "await buildVerifiedCreditPdf(p);", "await tester.runAsync(()=>buildVerifiedCreditPdf(p));")
        # Preserve both PDF magic-byte assertions, and make the runAsync result non-null.
        if s.count('bytes.take(5)') != 2:
            raise ValueError('Unexpected assertion structure')
        s = s.replace("expect(String.fromCharCodes(bytes.take(5))", "expect(bytes,isNotNull);\n    expect(String.fromCharCodes(bytes!.take(5))")
        # Widget tests otherwise have a different default timeout. Preserve
        # the original 30-second regression threshold.
        close = "expect(String.fromCharCodes(bytes!.take(5)),'%PDF-');\n  });"
        if s.count(close) != 2:
            raise ValueError('Unexpected PDF test endings')
        s = s.replace(close, "expect(String.fromCharCodes(bytes!.take(5)),'%PDF-');\n  },timeout:const Timeout(Duration(seconds:30)));")

    else:
        s = replace_once(s, "await tap(t,find.text('Generate statement'));",
                         "await tap(t,find.widgetWithText(FilledButton,'Generate statement'));")
    p.write_text(s)


def main():
    a = argparse.ArgumentParser()
    sub = a.add_subparsers(dest='command', required=True)
    c = sub.add_parser('classify')
    c.add_argument('component', type=Path)
    c.add_argument('journey', type=Path)
    r = sub.add_parser('repair')
    r.add_argument('cases')
    r.add_argument('target', choices=['pdf','journey'])
    args = a.parse_args()
    if args.command == 'classify':
        print(json.dumps(classify(args.component.read_text(errors='replace'), args.journey.read_text(errors='replace'))))
    else:
        cases = json.loads(args.cases)
        if not isinstance(cases,list) or any(c not in CASES for c in cases):
            raise ValueError('Unknown case')
        repair(Path('.'),cases,args.target)
        print('M50_RECIPE_APPLIED: '+args.target)


if __name__ == '__main__':
    main()
