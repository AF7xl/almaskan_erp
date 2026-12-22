import unittest
from m44_build_production import production_defines

class ProductionPackage(unittest.TestCase):
    def test_refuse_unapproved_or_shared_or_secret(self):
        e=dict(INFIT_PRODUCTION_BUILD_APPROVED="true",INFIT_PRODUCTION_REF="a"*20,
          INFIT_STAGING_REF="njzotqunubczpvhzmysb",INFIT_PRODUCTION_PUBLIC_KEY="sb_publishable_"+"b"*32,
          INFIT_PRODUCTION_SENTRY_DSN="https://"+"c"*32+"@o123.ingest.de.sentry.io/456")
        for change in ({"INFIT_PRODUCTION_REF":e["INFIT_STAGING_REF"]},
                       {"INFIT_PRODUCTION_BUILD_APPROVED":"false"},
                       {"INFIT_PRODUCTION_PUBLIC_KEY":"sb_secret_"+"x"*32},
                       {"INFIT_PRODUCTION_SENTRY_DSN":""},
                       {"INFIT_STAGING_SENTRY_DSN":e["INFIT_PRODUCTION_SENTRY_DSN"]}):
            with self.assertRaises(ValueError): production_defines({**e,**change},"d"*40)
        for operator in (True,False):
            result=production_defines(e,"d"*40,operator=operator)
            self.assertIn("--dart-define=ERP_ENV=production",result)
            self.assertIn("--dart-define=ERP_FOUNDER_PREVIEW="+str(operator).lower(),result)
            self.assertIn("--dart-define=ERP_SENTRY_TEST=false",result)
