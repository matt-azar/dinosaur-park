"""Exercise batch and wrapper failures offline with local JPEG and GLB fixtures."""
import contextlib
import io
import json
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


class QueueTest(unittest.TestCase):
    def setUp(self):
        self.stage = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.enterContext(patch.object(generate, 'SRC', self.stage))
        self.enterContext(patch('time.sleep'))
        self.queue = {'status_url': 'https://queue.fal.run/status',
                      'response_url': 'https://queue.fal.run/result'}
        self.prompts = {'goat': 'a goat'}
        (self.stage / 'refs').mkdir()

    def test_ambiguous_post_never_repeated(self):
        with patch('urllib.request.urlopen', side_effect=TimeoutError) as network:
            for _ in range(2):
                with self.assertRaisesRegex(RuntimeError, 'job history'):
                    generate.ref('goat', self.prompts)
            network.assert_called_once()
            self.assertEqual(network.call_args.args[0].method, 'POST')
        self.assertTrue(generate.pending(self.stage, 'ref', 'goat'))

    def test_timeout_and_failed_download_resume_same_job(self):
        result = {'images': [{'url': IMAGE.as_uri()}]}
        done = {'status': 'COMPLETED'}
        replies = [self.queue, {'status': 'IN_QUEUE'}, done, result, done, result]
        with patch.object(generate, 'call', side_effect=replies) as call:
            with patch('time.monotonic', side_effect=[0, 0, generate.POLL_SECONDS]):
                with self.assertRaises(TimeoutError):
                    generate.ref('goat', self.prompts)
            self.assertTrue(generate.pending(self.stage, 'ref', 'goat'))
            with self.assertRaisesRegex(RuntimeError, 'inputs changed'):
                generate.ref('goat', {'goat': 'a different goat'})
            with patch('urllib.request.urlretrieve', side_effect=ConnectionError):
                with self.assertRaises(ConnectionError):
                    generate.ref('goat', self.prompts)
            self.assertTrue(generate.pending(self.stage, 'ref', 'goat'))
            generate.ref('goat', self.prompts)
            self.assertEqual([c.args[0] for c in call.call_args_list],
                             ['https://queue.fal.run/fal-ai/nano-banana-2', self.queue['status_url']]
                             + [self.queue['status_url'], self.queue['response_url']] * 2)
        self.assertFalse(generate.pending(self.stage, 'ref', 'goat'))
        self.assertEqual(json.loads((self.stage / '.model/goat.ref.json').read_text()), {
            'request': generate.request_hash(*generate.ref_request('goat', self.prompts)),
            'output': generate.digest(IMAGE),
            'url': generate.digest(self.stage / 'refs/goat.url')})

    def test_get_retries(self):
        with patch('urllib.request.urlopen', side_effect=[ConnectionError(), io.BytesIO(b'{}')]) as network:
            self.assertEqual(generate.call(self.queue['status_url']), {})
            self.assertEqual(network.call_count, 2)

    def test_pending_job_protects_reference_pair(self):
        with patch.object(generate, 'call', side_effect=TimeoutError) as network:
            with self.assertRaises(RuntimeError):
                generate.ref('goat', self.prompts)
            with self.assertRaisesRegex(RuntimeError, 'pending reference'):
                generate.mesh('goat', self.prompts)
            network.assert_called_once()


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
        self.assertEqual(json.loads((self.stage / '.model/goat.mesh.json').read_text()), {
            'request': generate.request_hash(*generate.mesh_request('goat', IMAGE.as_uri())),
            'image': generate.digest(IMAGE), 'output': generate.digest(MODEL)})

    def test_changed_reference_blocks_submission(self):
        self.request.return_value = {'images': [{'url': IMAGE.as_uri()}]}
        self.assertEqual(self.batch('ref', 'goat')[0], 0)
        self.request.reset_mock()
        for path, replaced in [(self.link, b'wrong'), (self.image, b'\xff\xd8wrong\xff\xd9')]:
            original = path.read_bytes()
            path.write_bytes(replaced)
            self.assertIn('reference files changed', self.batch('mesh', 'goat')[2])
            path.write_bytes(original)
        self.request.assert_not_called()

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
