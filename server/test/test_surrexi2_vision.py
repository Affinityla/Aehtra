import base64, io, sys, unittest
from pathlib import Path
from PIL import Image

sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"pubblico"/"pod"))
from surrexi2_proxy import prepara

class VisionTest(unittest.TestCase):
    def body(self,url):
        return {"personalita":"surrexi2","messages":[{"role":"user","content":[
            {"type":"text","text":"Cosa vedi?"},
            {"type":"image_url","image_url":{"url":url}}]}]}
    def test_jpeg_and_no_remote(self):
        for url in ("https://example.org/a.jpg","file:///tmp/a","data:image/png;base64,AAAA"):
            with self.assertRaises(ValueError):
                prepara(self.body(url))
        b=io.BytesIO()
        Image.new("RGB",(150,80),"blue").save(b,format="JPEG")
        url="data:image/jpeg;base64,"+base64.b64encode(b.getvalue()).decode()
        self.assertEqual(prepara(self.body(url))["messages"][-1]["content"][1]["image_url"]["url"],url)
    def test_text_trims_old_turns(self):
        result=prepara({"personalita":"surrexi2","messages":[{"role":"user","content":"x"*4400},{"role":"assistant","content":"y"*4400},{"role":"user","content":"z"*4400}]})
        self.assertEqual(len(result["messages"]),2)
        self.assertEqual(result["messages"][-1]["content"],"z"*4400)
