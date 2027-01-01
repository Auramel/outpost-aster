"""Game-free checks for the High fixture, its durable receipts and Metal parsing.

python3 -B scripts/oa_workspace.py run --task high81 --expect-gb .01 -- \
 python3.13 -B tests/stage81_gpu_test.py -v
"""
from contextlib import ExitStack, nullcontext, redirect_stdout
import csv
from io import StringIO
import json
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

import stage81_gpu as gpu
from stage81_gpu_metal import channels, comparable, summarize


def capture(compute):
    """Five complete frames plus edges, with overlapping queues."""
    names = "start duration channel-name frame-number event-depth state process".split()
    xml = '<trace><schema name="metal-gpu-intervals">' + "".join(
        f"<col><mnemonic>{n}</mnemonic></col>" for n in names) + "</schema>"

    def span(i, name, start, duration):
        frame = f"<frame>{i}</frame>" if i is not None else "<sentinel/>"
        return (f"<row><time>{start}</time><duration>{duration}</duration><channel>{name}</channel>"
                f"{frame}<depth>0</depth><state>Active</state><process><pid>71</pid></process></row>")

    for i in range(7):
        xml += span(i, "Vertex", 0, 2_000_000) + span(i, "Fragment", 1_000_000, 2_000_000)
        if i in compute:
            xml += span(i, "Compute", 1_500_000, compute[i])
    xml += span(None, "Compute", 0, 500_000) + "</trace>"
    samples = [3.] * 5
    return dict(frames=5, gpu_ms=3., mean_ms=3., samples=samples, unassigned_ms=.5,
                channels=channels(StringIO(xml), 71, samples))


class MetalTest(unittest.TestCase):
    def test_unassigned_compute_is_not_zero(self):
        row = summarize(capture({}))
        self.assertIsNone(row["gpu_compute"])
        self.assertEqual((row["gpu_compute_frames"], row["gpu_unassigned_total"]), (0, .5))
        self.assertEqual((row["gpu_vertex"], row["gpu_fragment"], row["gpu_excess_ms"]), (2., 2., 1.))

    def test_partial_and_explicit_zero(self):
        partial = dict(summarize(capture({2: 500_000})), gpu_frames=5)
        zero = dict(summarize(capture(dict.fromkeys(range(7), 0))), gpu_frames=5)
        self.assertEqual((partial["gpu_compute"], partial["gpu_compute_frames"]), (.5, 1))
        self.assertEqual((zero["gpu_compute"], zero["gpu_compute_frames"]), (0, 5))
        self.assertFalse(comparable(partial, zero, "gpu_compute"))
        self.assertTrue(comparable(partial, zero, "gpu_vertex"))

    def test_corrupt_union_rejected(self):
        data = capture({})
        data["channels"]["rows"][0][-1] += .25
        with self.assertRaisesRegex(ValueError, "channel union"):
            summarize(data)


def state(kind, population, eye):
    return dict(variant=kind, focus=True, hz=60, scale=1, cap=0, vsync=0, pending=population,
                step=1020, clock=17, eye=eye, fov=70, far=200, storm=1, swarm={"active_pages":12},
                buffers=dict(viewport="(3440, 1440)", internal="(3440, 1440)", upscale=0,
                             aa=0 if kind in ("aa", "ao_aa", "no_depth") else 6),
                ssao=kind not in ("ao", "ao_aa", "no_depth"), depth=kind != "no_depth",
                ssr=False, ssil=False, volumetric=False, glow=kind != "glow", fog=kind != "fog",
                sun_shadow=kind not in ("sun_shadows", "shadows"), sun=kind != "sun",
                lamps=int(kind != "lamps"), local_shadow=int(kind not in ("local_shadows", "shadows")),
                cascades=0 if kind == "cascade" else 2, shadow_range=100, film=True, lod=1, texture_bias=0,
                vram=10, texture_mem=6, buffer_mem=4, changes=int(kind != "full"), draws=80, prim=4000,
                shadow=500, shadow_draws=10, raw=[20_000] * 25)


class ReceiptTest(unittest.TestCase):
    def setUp(self):
        stack = ExitStack()
        self.addCleanup(stack.close)
        root = Path(stack.enter_context(tempfile.TemporaryDirectory(dir=os.environ["OA_TASK_DIR"])))
        self.out = root / "results/test"
        self.eye = "same"
        self.calls = []
        self.app = "same"
        stack.enter_context(patch.dict(os.environ, OA_TASK_DIR=str(root)))
        stack.enter_context(patch.multiple(gpu, BASE=root/"build", RESULTS=root/"results",
                            pack_digest=lambda path: self.app, inputs=lambda: {"driver":"test"},
                            preflight=lambda *args: None, supervise=lambda *args: None))
        lock = stack.enter_context(patch.object(gpu, "Workspace"))
        lock.return_value.task_lock.return_value = nullcontext()
        stack.enter_context(patch.multiple(gpu.stage8, D=root, wait_for_idle=lambda: None, trial=self.trial))
        stack.enter_context(patch.object(gpu.gm.probe, "build", self.build))
        stack.enter_context(patch.object(gpu.gm, "sample", lambda path, *_: json.loads(path.read_text())["row"]))

    def build(self, folder, instrument, disposable):
        self.assertTrue(disposable)
        folder.mkdir()
        for name in ("import.log", "export.log"):
            (folder / name).touch()

    def trial(self, label, tag, quality, case, n, key, trace):
        mode = os.environ["ASTER_GPU81"]
        self.calls.append(mode)
        path = gpu.stage8.D / label / tag / f"{quality}_{case}_{n}_{key}"
        path.mkdir(parents=True)
        end = state(mode, n, self.eye)
        shots = [state(name, n, self.eye) for name in os.environ["ASTER_GPU81_FREEZE"].split(",") if name]
        record = dict(losses=0, warm=12, intervals=25, page=48, shots=shots,
                      edges=[dict(end, step=60, clock=1), end])
        row = dict(machine="test", quality=quality, case=case, n=n, key=key, tag=tag, fps=50,
                   live0=n, live1=n, step0=60, step1=1020, opening="stock", guns_initial="stock")
        if trace:
            row.update(gpu=3., gpu_frames=5)
            data = capture({} if mode == "swarm" else dict.fromkeys(range(7), 500_000))
            (path / "metal.json").write_text(json.dumps(data))
        (path / "battle.log").write_text("GPU81 " + json.dumps(record))
        sample = dict(view={"active_pages":12})
        (path / "result.json").write_text(json.dumps(dict(row=row, samples=[sample] * 5)))

    def invoke(self, flags):
        with patch.object(sys, "argv", ["stage81_gpu.py", "test", *flags.split()]), redirect_stdout(StringIO()):
            gpu.main()

    def test_freeze_then_reuse_metal(self):
        self.invoke("--cases air/1500/71 ground/1500/71 air/3000/71 --freeze")
        args = "--reuse --cases air/1500/71 --trace full swarm swarm_color swarm_shadows ao shadows"
        self.invoke(args)
        self.invoke(args)
        self.assertEqual(self.calls, ["full"] * 4 + ["swarm", "swarm_color", "swarm_shadows", "ao", "shadows"])
        self.assertEqual(len(json.loads((self.out/"windows.json").read_text())), 9)
        with (self.out/"poses.csv").open() as stream:
            self.assertEqual(len(list(csv.DictReader(stream))), 3 * len(gpu.snapshot_order(gpu.DEFAULT)))
        with (self.out/"metal.csv").open() as stream:
            rows = list(csv.DictReader(stream))
        self.assertEqual((rows[1]["gpu_compute"], rows[1]["saved_gpu_compute"]), ("", ""))
        self.assertEqual(float(rows[2]["saved_gpu_compute"]), 0.)

    def test_bad_pair_does_not_poison_reuse(self):
        self.invoke("--live full")
        files = [self.out/"windows.json", self.out/"live.csv"]
        before = [f.read_bytes() for f in files]
        self.eye = "changed"
        with self.assertRaisesRegex(ValueError, "Unmatched camera"):
            self.invoke("--reuse --live swarm")
        self.assertEqual([f.read_bytes() for f in files], before)
        self.assertEqual(len(list((self.out/gpu.LABEL).glob("window-*"))), 2)
        self.eye = "same"
        self.invoke("--reuse --live swarm")
        self.assertEqual(self.calls, ["full", "swarm", "swarm"])
        self.assertEqual(len(json.loads(files[0].read_text())), 2)

    def test_modified_app_during_sampling(self):
        self.invoke("--live full")
        before = (self.out/"windows.json").read_bytes()
        original = self.trial

        def changed(*args, **kwargs):
            original(*args, **kwargs)
            self.app = "changed"

        with patch.object(gpu.stage8, "trial", changed), self.assertRaisesRegex(ValueError, "signed app"):
            self.invoke("--reuse --live swarm")
        self.assertEqual((self.out/"windows.json").read_bytes(), before)

    def test_derived_reports_rebuilt_without_rerun(self):
        with patch.object(gpu, "publish", side_effect=KeyboardInterrupt), self.assertRaises(KeyboardInterrupt):
            self.invoke("--live full")
        self.assertTrue((self.out/"windows.json").exists())
        self.invoke("--reuse --live full")
        self.assertEqual(self.calls, ["full"])
        self.assertTrue((self.out/"live.csv").exists())


if __name__ == "__main__":
    gpu.supervise("high81", 10_000_000)
    unittest.main()
