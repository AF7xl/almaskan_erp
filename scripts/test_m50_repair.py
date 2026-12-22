import unittest
from m50_repair import classify, CASES, replace_once, blob

class RepairTests(unittest.TestCase):
    def test_only_known_cases(self):
        component = '\n'.join(f'##[group] {n} (failed)\nTimeoutException after 0:00:30.000000' for n in
            ['draft PDF produces real PDF bytes','verified credit PDF needs reconciled immutable document'])
        journey = 'Found 0 widgets\n"Outstanding invoice statement": []>'
        self.assertEqual(classify(component,journey),list(CASES))
        self.assertEqual(classify(component.replace('(failed)','(passed)'),''),[])
        self.assertEqual(classify('Other failure\nTimeoutException after 0:00:30','Outstanding invoice statement'),[])
    def test_exact_change(self):
        self.assertEqual(replace_once('abc','b','x'),'axc')
        for data in ['abcabc','xx']:
            with self.assertRaises(ValueError): replace_once(data,'abc','x')
    def test_blob(self):
        self.assertEqual(blob(b'hello\n'),'ce013625030ba8dba906f756967f9e9ca394464a')

if __name__ == '__main__':
    unittest.main()
