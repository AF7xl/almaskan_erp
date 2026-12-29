import unittest
from m24_ci_triage import summarize

class TriageTests(unittest.TestCase):
    def run_metadata(self):
        return {"name":"ERP validation","head_sha":"a"*40,"id":123,"run_attempt":1,"conclusion":"failure"}
    def test_classification_and_no_log_leak(self):
        result=summarize(self.run_metadata(),[
            {"name":"validate","conclusion":"failure","steps":[
                {"name":"Analyze","conclusion":"failure","output":"SECRET FIXTURE"},
                {"name":"UNTRUSTED SECRET FIXTURE","conclusion":"failure"},
                {"name":"Test","conclusion":"skipped"}]},
            {"name":"windows-release","conclusion":"success"}])
        self.assertEqual(result["findings"],[
            {"job":"application","check":"flutter_analysis"},
            {"job":"application","check":"other_step"}])
        self.assertNotIn("SECRET",str(result))
    def test_unknown_job_and_duplicate_steps(self):
        result=summarize(self.run_metadata(),[{"name":"unknown secret",
            "conclusion":"failure","steps":[{"name":"unknown secret","conclusion":"failure"}]*3}])
        self.assertEqual(result["findings"],[{"job":"other_job","check":"other_step"}])
    def test_bad_metadata(self):
        for change in [{"head_sha":"<script>"},{"id":True},{"run_attempt":0},
                       {"name":"untrusted"},{"conclusion":"success"}]:
            with self.assertRaises(ValueError):
                summarize(self.run_metadata()|change,[])
    def test_latest_maintenance_categories(self):
        steps=[{"name":"M29 private backend incident reporting tests","conclusion":"failure"},{"name":"Verify signed Stripe and durable receipt activate isolated ERP exactly once","conclusion":"failure"}]
        result=summarize(self.run_metadata(),[{"name":"validate","conclusion":"failure","steps":steps}])
        self.assertEqual(result["findings"],[{"job":"application","check":"backend_incident_reporting"},{"job":"application","check":"stripe_erp_integration"}])
    def test_qa_reports_do_not_expose_raw_logs(self):
        result=summarize(self.run_metadata()|{"name":"M49 browser customer acceptance"},[
            {"name":"chrome-customer-journey","conclusion":"failure","steps":[
              {"name":"Chrome UI through registration, estimation, quote, invoice, payment and reports","conclusion":"failure","output":"PRIVATE FIXTURE"}]}])
        self.assertEqual(result["findings"],[{"job":"qa_customer_journey","check":"qa_browser_journey"}])
        self.assertNotIn("PRIVATE",str(result))
    def test_missing_details(self):
        self.assertEqual(summarize(self.run_metadata(),[])["findings"],
                         [{"job":"unknown","check":"inspect_workflow"}])
if __name__=="__main__":
    unittest.main()
