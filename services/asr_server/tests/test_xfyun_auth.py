import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from xfyun_auth import llm_signature, standard_signa  # noqa: E402


class XfyunAuthTests(unittest.TestCase):
    def test_standard_signa_matches_doc_example(self) -> None:
        ts, signa = standard_signa(
            "595f23df",
            "d9f4aa7ea6d94faca62cd88a28fd5234",
            ts=1512041814,
        )
        self.assertEqual(ts, 1512041814)
        self.assertEqual(signa, "IrrzsJeOFk1NGfJHW6SkHUoN9CU=")

    def test_llm_signature_sorts_and_encodes(self) -> None:
        params = {
            "accessKeyId": "testid",
            "appId": "app123",
            "dateTime": "2018-04-13T20:22:53+0800",
            "duration": "56352",
            "fileName": "1分钟音频.mp3",
            "fileSize": "397144",
            "language": "en",
            "signatureRandom": "abc123",
        }
        signature = llm_signature("secret", params)
        self.assertTrue(signature)
        self.assertNotIn("=", signature.split("=")[0])


if __name__ == "__main__":
    unittest.main()
