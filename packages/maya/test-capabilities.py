import json
import os
import shutil
from pathlib import Path
import sys
import unittest
from unittest.mock import Mock
import urllib.request


root = Path(sys.argv.pop(1))
sys.path.insert(0, str(root))
os.environ["MAYA_UPDATE_CHECK"] = "0"
os.environ["MAYA_SAVINGS_PATH"] = "off"

from serve.frontend import ChatTemplate
from serve.server import ByteTokenizer, MockEngine, Service, Vision, serve


class Capabilities(unittest.TestCase):
    def test_vision_gpu_flag_distinguishes_false_from_device_zero(self):
        for gpu, enabled in ((False, False), (True, True), (0, True)):
            with self.subTest(gpu=gpu):
                vision = Vision({"exe": "unused", "mmproj": "unused", "gpu": gpu}, start=False)
                self.addCleanup(shutil.rmtree, vision.dir, ignore_errors=True)
                self.assertEqual("--gpu" in vision.args, enabled)

    def check_metadata(self, template, vision, modalities):
        tokenizer = ByteTokenizer()
        service = Service(
            MockEngine(tokenizer, "unused"), tokenizer, ChatTemplate(root / template)
        )
        service.vision = Mock(spec=Vision) if vision else None
        httpd = serve(service, port=0)
        base = f"http://127.0.0.1:{httpd.server_address[1]}"
        try:
            with urllib.request.urlopen(base + "/health", timeout=10) as response:
                health = json.load(response)
            with urllib.request.urlopen(base + "/v1/models", timeout=10) as response:
                models = json.load(response)
            self.assertEqual(health["images"], "image" in modalities)
            self.assertEqual(health["videos"], "video" in modalities)
            self.assertEqual(
                models["data"][0]["architecture"]["input_modalities"], modalities
            )
        finally:
            httpd.shutdown()
            httpd.server_close()

    def test_inkling_advertises_only_supported_inputs(self):
        for vision in (False, True):
            with self.subTest(vision=vision):
                self.check_metadata(
                    "tools/ik2/chat_template.jinja", vision,
                    ["text", "image"] if vision else ["text"],
                )

    def test_generic_encoder_retains_video_support(self):
        self.check_metadata(
            "serve/chat_template.jinja", True, ["text", "image", "video"]
        )


unittest.main()
