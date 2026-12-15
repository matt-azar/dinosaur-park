"""Exercise batch and wrapper failures offline with local JPEG and GLB fixtures."""
import contextlib
import io
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

import generate

ROOT = Path(__file__).resolve().parents[2]
IMAGE = ROOT / 'assets/environment/bollard.jpg'
MODEL = ROOT / 'assets/models/ankylosaur.glb'


class GenerationTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.stage = Path(folder.name)
        self.refs = self.stage / 'refs'
        self.refs.mkdir()
        self.image = self.refs / 'goat.jpg'
        self.link = self.refs / 'goat.url'
        self.mesh = self.stage / 'goat.glb'
        self.enterContext(patch.object(generate, 'SRC', self.stage))
        self.request = self.enterContext(patch.object(generate, 'run'))

    def batch(self, step, *names):
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            code = generate.batch(step, names)
        return code, out.getvalue(), err.getvalue()

    def test_mixed_batch(self):
        self.request.return_value = {'images': [{'url': IMAGE.as_uri()}]}
        self.assertEqual(self.batch('ref', 'goat')[0], 0)
        self.assertEqual(self.image.read_bytes(), IMAGE.read_bytes())
        self.assertEqual(self.link.read_text(), IMAGE.as_uri())
        (self.refs / 'pig.jpg').write_bytes(IMAGE.read_bytes())
        self.request.reset_mock()
        self.request.return_value = {'model_glb': {'url': MODEL.as_uri()}}
        code, out, err = self.batch('mesh', 'pig', 'goat', 'vulture', 'goat')
        self.assertEqual(code, 1)
        self.assertIn('pig FAILED', err)
        self.assertIn('vulture FAILED', err)
        self.assertIn('goat mesh ok', out)
        self.request.assert_called_once()
        self.assertEqual(self.request.call_args.args[1]['input_image_url'], IMAGE.as_uri())
        self.assertEqual(self.mesh.read_bytes(), MODEL.read_bytes())

    def test_interrupted_and_short_downloads(self):
        def interrupt(url, destination):
            destination.write_bytes(b'partial')
            raise ConnectionError('disconnected')

        self.link.write_text('old')
        for target, source in [(self.mesh, MODEL), (self.image, IMAGE)]:
            target.write_bytes(source.read_bytes())
            with patch('urllib.request.urlretrieve', side_effect=interrupt):
                with self.assertRaises(ConnectionError):
                    generate.fetch('unused', target)
            self.assertEqual(target.read_bytes(), source.read_bytes())
            short = self.stage / 'short'
            short.write_bytes(source.read_bytes()[:-10])
            with self.assertRaises(ValueError):
                generate.fetch(short.as_uri(), target)
            self.assertEqual(target.read_bytes(), source.read_bytes())
            self.assertEqual(self.link.read_text(), 'old')

    def test_failed_publication(self):
        original = Path.replace
        for target in (self.image, self.link, self.mesh):
            def replace(path, destination):
                if destination == target and path.name == target.name:
                    raise OSError('rename failed')
                return original(path, destination)

            self.image.write_bytes(b'old image')
            self.link.write_text('old URL')
            self.mesh.write_bytes(b'old mesh')
            with patch.object(Path, 'replace', replace), self.assertRaises(OSError):
                if target == self.mesh:
                    generate.fetch(MODEL.as_uri(), self.mesh)
                else:
                    generate.fetch(IMAGE.as_uri(), self.image)
            self.assertEqual(self.image.read_bytes(), b'old image')
            self.assertEqual(self.link.read_text(), 'old URL')
            self.assertEqual(self.mesh.read_bytes(), b'old mesh')
            self.assertEqual(set(self.refs.iterdir()), {self.image, self.link})

    def test_wrapper_stops_on_missing_url_and_failed_redo(self):
        # No URL on disk, so even the real child cannot submit a request.
        self.image.write_bytes(IMAGE.read_bytes())
        for steps in (['--only', 'mesh'], ['--only', 'mesh,fit,pack', '--redo', 'mesh'],
                      ['--only', 'ref']):
            redo = '--redo' in steps
            if redo:
                self.mesh.write_bytes(MODEL.read_bytes())
            result = subprocess.run(
                [sys.executable, 'tools/environment/model.py', '--stage', self.stage, *steps, 'goat'],
                cwd=ROOT, capture_output=True, text=True, timeout=20)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn('goat.url', result.stderr)
            self.assertNotIn('Done.', result.stdout)
            self.assertNotIn('livestock.py', result.stdout)
            self.assertNotIn('pack.gd', result.stdout)
            if redo:
                self.assertEqual(self.mesh.read_bytes(), MODEL.read_bytes())
            elif 'mesh' in steps:
                self.assertFalse(self.mesh.exists())


if __name__ == '__main__':
    unittest.main()
