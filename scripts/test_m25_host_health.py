import io
import json
import unittest
from m25_host_health import check
class Response(io.BytesIO):
    status=200
    def __init__(self,body,headers):
        super().__init__(body)
        self.headers=headers
class Fake:
    def __init__(self,commit="a"*40,headers=None,target="demo"):
        self.target=target
        self.commit=commit
        self.headers=headers if headers is not None else {"X-Content-Type-Options":"nosniff","X-Frame-Options":"DENY"}
    def open(self,request,timeout):
        assert "Authorization" not in request.headers
        if request.full_url.endswith("/index.html"):
            return Response(b'<script src="flutter_bootstrap.js"></script>',self.headers)
        return Response(json.dumps({"schema":1,"target":self.target,"commit":self.commit}).encode(),{})
class HostHealthTests(unittest.TestCase):
    def test_expected_release(self):
        self.assertTrue(check("https://example.invalid","demo","a"*40,Fake()))
    def test_private_operator_identity_not_production(self):
        fake=Fake(target="staging-operator")
        self.assertTrue(check("https://example.invalid","staging-operator","a"*40,fake))
        with self.assertRaises(ValueError):check("https://example.invalid","operator","a"*40,fake)
    def test_failure_states(self):
        for fake in (Fake("b"*40),Fake(headers={})):
            with self.assertRaises(ValueError):check("https://example.invalid","demo","a"*40,fake)
        with self.assertRaises(ValueError):check("http://example.invalid","demo","a"*40,Fake())
if __name__=="__main__":unittest.main()
