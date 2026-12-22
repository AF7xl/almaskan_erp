import json
import unittest
from m50_qa_seer_bridge import envelope

class BridgeTests(unittest.TestCase):
    dsn='https://'+'a'*32+'@o123.ingest.de.sentry.io/4512626756288592'
    report={'run_id':12,'attempt':1,'commit':'f'*40,'workflow':'qa_browser',
       'findings':[{'job':'qa_customer_journey','check':'qa_browser_journey','raw':'PRIVATE'}]}
    def test_synthetic_only(self):
        one=envelope(self.report,self.dsn)
        header,item,event=one.splitlines()
        data=json.loads(event)
        self.assertEqual(data['environment'],'qa')
        self.assertEqual(data['event_id'],json.loads(header)['event_id'])
        self.assertEqual(json.loads(item)['length'],len(event))
        self.assertNotIn(b'PRIVATE',one)
        self.assertEqual(data['event_id'],json.loads(envelope(self.report,self.dsn).splitlines()[0])['event_id'])
    def test_wrong_target_or_untrusted_check_denied(self):
        for dsn in ['https://example.org','https://'+'a'*32+'@o123.ingest.us.sentry.io/4512626756288592',self.dsn+'0']:
            with self.assertRaises(ValueError):envelope(self.report,dsn)
        with self.assertRaises(ValueError):
            envelope(self.report|{'findings':[{'job':'secret','check':'other_step'}]},self.dsn)

if __name__=='__main__':
    unittest.main()
