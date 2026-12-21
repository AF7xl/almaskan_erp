import io
import unittest
from m30_private_staging_check import PATHS,check
TEAM="infit-fixture.cloudflareaccess.com"
ROOTS=["https://customer.example.invalid","https://operator.example.invalid"]


class Response(io.BytesIO):
    def __init__(self,status,location=None):
        super().__init__(b"")
        self.status=status
        self.headers={} if location is None else {"Location":location}


class Fake:
    def __init__(self,reply=None):
        self.calls=[]
        self.reply=reply or (lambda url: Response(302,"https://"+TEAM+"/cdn-cgi/access/login/test"))
    def open(self,request,timeout):
        assert request.get_method()=="GET"
        assert not any(x.lower() in ("authorization","cookie","cf-access-client-secret")
                       for x in request.headers)
        self.calls.append(request.full_url)
        return self.reply(request.full_url)


class PrivateStagingCheck(unittest.TestCase):
    def test_both_origins_aliases_all_paths(self):
        f=Fake()
        result=check(ROOTS+["https://preview.example.invalid"],TEAM,f)
        self.assertEqual(len(f.calls),3*len(PATHS))
        self.assertTrue(result["anonymous_access_denied"])
        self.assertFalse(result["authenticated_acceptance"])
    def test_denial_without_redirect(self):
        for status in (401,403):
            self.assertTrue(check(ROOTS,TEAM,Fake(lambda _:Response(status)))["anonymous_access_denied"])
    def test_rejects_public_asset_even_if_index_protected(self):
        f=Fake(lambda url: Response(200 if url.endswith("main.dart.js") else 403))
        with self.assertRaises(ValueError): check(ROOTS,TEAM,f)
    def test_rejects_wrong_redirect_and_nonproof_status(self):
        for reply in (Response(302,"https://other.cloudflareaccess.com/cdn-cgi/access/login/test"),
                      Response(302,"https://"+TEAM+"/elsewhere"),
                      Response(302,"https://"+TEAM+"@evil.example/cdn-cgi/access/login/test"),
                      Response(404),Response(503),Response(200)):
            with self.subTest(status=reply.status), self.assertRaises(ValueError):
                check(ROOTS,TEAM,Fake(lambda _:reply))
    def test_invalid_targets(self):
        for roots in ([ROOTS[0]],ROOTS+[ROOTS[0]+"/"],
                      [ROOTS[0],"http://operator.example.invalid"],
                      [ROOTS[0],"https://127.0.0.1"],
                      [ROOTS[0],"https://operator.example.invalid:443"],
                      [ROOTS[0],"https://operator.example.invalid/private"],
                      [ROOTS[0],"https://"+TEAM]):
            with self.assertRaises(ValueError):check(roots,TEAM,Fake())
        for host in ("https://"+TEAM,"evil.example",TEAM+".evil.example"):
            with self.assertRaises(ValueError):check(ROOTS,host,Fake())


if __name__=="__main__":
    unittest.main()
