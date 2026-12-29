#!/usr/bin/env python3
"""Whole-command validation, including option ordering and new-output ownership."""

import hashlib
import math
from fractions import Fraction
import json
import tempfile
import subprocess
from pathlib import Path

from acceptance import ROOT, run, write_pcm

with tempfile.TemporaryDirectory(prefix="murmur-commands-") as temp:
    base = Path(temp)
    source = base / "recording.wav"
    write_pcm(source, [2000, -2000] * 100)
    document = base / "edit.mur"
    run("init", source, document)
    original = document.read_bytes()
    run("init", source, document, ok=False)
    assert original == document.read_bytes()
    assert json.loads(run("plan", document).stdout)["frames"] == 200
    run("explain", document, "0")
    run("explain", document, "200", ok=False)
    # A separate literal oracle enumerates the output frames of each small
    # selection; the actual Scheme range command must not do so.
    for native, rate in ((8000, 8000), (8000, 12000), (16000, 8000)):
        fixture = base / f"range-{native}-{rate}.wav"
        write_pcm(fixture, [100, -100] * (native // 20), rate=native)
        edit = base / f"range-{native}-{rate}.mur"
        edit.write_text(f"""(murmur (version 1) (rate {rate}) (channels 1)
          (source field (path "{fixture.name}"))
          (redact field (from 1/100) (to 2/100) (guard 0) (mode mute))
          (redact field (from 3/100) (to 4/100) (guard 0) (mode noise))
          (clip first (source field) (from 0) (to 1/20) (at 1/100))
          (clip repeated (source field) (from 1/100) (to 1/25) (at 1/25)))\n""")
        clip_specs = [
            ("first", 0, native // 20, rate // 100, rate // 20),
            ("repeated", native // 100, native // 25, rate // 25, 3 * rate // 100),
        ]
        total = max(at + count for _, _, _, at, count in clip_specs)
        redactions = [(native // 100, native // 50, "mute"),
                      (3 * native // 100, native // 25, "noise")]
        support = 0 if native == rate else 1 + math.ceil(16 / (0.94 * min(1.0, rate / native)))
        selections = [(0, rate // 100), (rate // 100, rate // 100 + 1),
                      (rate // 25 - 2, rate // 25 + 4),
                      (rate // 25, rate // 25 + 8), (0, total),
                      (total - 1, total), (total, total)]
        browser_plan = json.loads(run("plan", edit).stdout)
        browser = subprocess.run(
            ["node", "-e", """const m=require('./src/murmur/assets/review-core.js');
const x=JSON.parse(require('fs').readFileSync(0,'utf8'));
console.log(JSON.stringify(x.selections.map(([a,b])=>m.rangePreview(x.plan,a,b))));"""],
            input=json.dumps({"plan": browser_plan, "selections": selections}),
            text=True, capture_output=True, cwd=ROOT, check=True, timeout=40)
        browser_results = json.loads(browser.stdout)
        for selection_index, (start, end) in enumerate(selections):
            expected = []
            for clip, source_start, source_end, at, count in clip_specs:
                frames = [f for f in range(start, end) if at <= f < at + count]
                if not frames:
                    continue
                centers = [Fraction(source_start) + Fraction((f-at)*native, rate) for f in frames]
                left = min(max(source_start, math.floor(c) - support) for c in centers)
                right = max(min(source_end, math.floor(c) + support + 1) for c in centers)
                masks = []
                for mask_start, mask_end, mode in redactions:
                    mask_lo, mask_hi = max(left, mask_start), min(right, mask_end)
                    if mask_lo < mask_hi:
                        masks.append({"start": mask_lo, "end": mask_hi, "mode": mode})
                expected.append({"clip": clip, "source": "field",
                                 "outputStart": frames[0], "outputEnd": frames[-1] + 1,
                                 "firstPosition": str(centers[0]), "lastPosition": str(centers[-1]),
                                 "stencilHull": [left, right], "overlappingMasks": masks})
            coverage = []
            if expected:
                hulls = [c["stencilHull"] for c in expected]
                lo, hi = min(a for a, b in hulls), max(b for a, b in hulls)
                segments = []
                depths = []
                for i in range(lo, hi):
                    depth = sum(a <= i < b for a, b in hulls)
                    depths.append(depth)
                    if segments and segments[-1]["depth"] == depth:
                        segments[-1]["end"] = i+1
                    else:
                        segments.append({"start": i, "end": i+1, "depth": depth})
                coverage.append({"source": "field", "distinctFrames": sum(d>0 for d in depths),
                                 "clipFrameMeasure": sum(depths),
                                 "maskedDistinctFrames": sum(d>0 and any(a<=i<b for a,b,_ in redactions)
                                                             for i,d in enumerate(depths,lo)),
                                 "maxDepth": max(depths), "segments": segments})
            actual = json.loads(run("explain-range", edit, start, end).stdout)
            assert actual == {"start": start, "end": end, "stage": "pre-effect mix",
                              "contributors": expected, "sourceCoverage": coverage}, (native, rate, start, end, actual)
            assert actual == browser_results[selection_index], (native, rate, start, end)
            assert str(fixture) not in json.dumps(actual)
        for start, end in ((-1, 0), (10, 9), (0, total + 1)):
            run("explain-range", edit, start, end, ok=False)
    # Distinct source identities stay separate; repeated coverage and the
    # internal hole are literal native-coordinate counts, not output counts.
    field = base / "range-coverage-field.wav"
    aux = base / "range-coverage-aux.wav"
    write_pcm(field, [100, -100] * 400)
    write_pcm(aux, [200, -200] * 400)
    edit = base / "range-coverage.mur"
    edit.write_text(f"""(murmur (version 1) (rate 8000) (channels 1)
      (source field (path "{field.name}"))
      (source aux (path "{aux.name}"))
      (redact field (from 1/200) (to 3/400) (guard 0))
      (redact field (from 1/32) (to 27/800) (guard 0))
      (clip left (source field) (to 1/100))
      (clip right (source field) (from 3/100) (to 1/25) (at 1/100))
      (clip again (source field) (to 1/100) (at 1/50))
      (clip other (source aux) (to 1/100)))\n""")
    two_source_report = json.loads(run("explain-range", edit, 0, 240).stdout)
    two_source_plan = json.loads(run("plan", edit).stdout)
    two_source_browser = subprocess.run(
        ["node", "-e", """const m=require('./src/murmur/assets/review-core.js');
const plan=JSON.parse(require('fs').readFileSync(0,'utf8'));
console.log(JSON.stringify(m.rangePreview(plan,0,240)));"""],
        input=json.dumps(two_source_plan), text=True, capture_output=True, cwd=ROOT,
        check=True, timeout=40)
    assert two_source_report == json.loads(two_source_browser.stdout)
    coverage = two_source_report["sourceCoverage"]
    assert coverage == [
        {"source": "field", "distinctFrames": 160, "clipFrameMeasure": 240,
         "maskedDistinctFrames": 40, "maxDepth": 2,
         "segments": [{"start": 0, "end": 80, "depth": 2},
                      {"start": 80, "end": 240, "depth": 0},
                      {"start": 240, "end": 320, "depth": 1}]},
        {"source": "aux", "distinctFrames": 80, "clipFrameMeasure": 80,
         "maskedDistinctFrames": 0, "maxDepth": 1,
         "segments": [{"start": 0, "end": 80, "depth": 1}]},
    ]
    # Changing only masked native samples cannot affect the public range
    # explanation, including the per-source coverage and mask measure.
    changed = [100, -100] * 400
    for i in list(range(40, 60)) + list(range(250, 270)):
        changed[i] = (i * 7919) % 60000 - 30000
    variant = base / "range-coverage-field-variant.wav"
    write_pcm(variant, changed)
    revised = base / "range-coverage-variant.mur"
    revised.write_text(edit.read_text().replace(field.name, variant.name))
    assert run("explain-range", edit, 0, 240).stdout == run("explain-range", revised, 0, 240).stdout
    print("source coverage: two-source exact union/depth/mask and masked-sample noninterference")
    # A genuine large rendered schedule with only a tiny source. The range query
    # must not allocate or enumerate 160 million output frames; the two hulls
    # and their overlap stay exact, even with a huge intervening silent gap.
    long_edit = base / "range-long-silent-gap.mur"
    long_edit.write_text(f"""(murmur (version 1) (rate 8000) (channels 1)
      (source field (path "{field.name}"))
      (clip first (source field) (to 1/100))
      (clip distant (source field) (to 1/100) (at 20000)))\n""")
    long_frames = 160000080
    long_plan = json.loads(run("plan", long_edit).stdout)
    assert long_plan["frames"] == long_frames
    long_report = run("explain-range", long_edit, 0, long_frames)
    full = json.loads(long_report.stdout)
    assert len(long_report.stdout) < 4096
    assert full["sourceCoverage"] == [
        {"source": "field", "distinctFrames": 80, "clipFrameMeasure": 160,
         "maskedDistinctFrames": 0, "maxDepth": 2,
         "segments": [{"start": 0, "end": 80, "depth": 2}]}
    ]
    assert [(r["outputStart"], r["outputEnd"]) for r in full["contributors"]] == [
        (0, 80), (160000000, 160000080)]
    quiet = json.loads(run("explain-range", long_edit, 80, 160000000).stdout)
    assert quiet == {"start": 80, "end": 160000000, "stage": "pre-effect mix",
                     "contributors": [], "sourceCoverage": []}
    long_browser = subprocess.run(
        ["node", "-e", """const m=require('./src/murmur/assets/review-core.js');
const plan=JSON.parse(require('fs').readFileSync(0,'utf8'));
for(const [start,end] of [[-1,0],[0.1,1],[10,9],[0,plan.frames+1]]) {
  try { m.rangePreview(plan,start,end); throw new Error('accepted invalid range'); }
  catch(e) { if(!(e instanceof RangeError)) throw e; }
}
console.log(JSON.stringify([m.rangePreview(plan,0,plan.frames),m.rangePreview(plan,80,160000000)]));"""],
        input=json.dumps(long_plan), text=True, capture_output=True, cwd=ROOT,
        check=True, timeout=10)
    assert json.loads(long_browser.stdout) == [full, quiet]
    print("large range parity: 160,000,080 scheduled frames, two hulls, interior silence, four invalid browser bounds")
    # 600 disjoint one-frame masks, repeated in 200 clips, exceed the
    # 100,000 row budget. No partial JSON may be published.
    budget_source = base / "range-budget.wav"
    write_pcm(budget_source, [100, -100] * 800)
    budget_edit = base / "range-budget.mur"
    masks = " ".join(f"(redact field (from {i}/8000) (to {i+1}/8000) (guard 0))"
                     for i in range(0, 1200, 2))
    clips = " ".join(f"(clip clip{i} (source field) (to 1/5))" for i in range(200))
    budget_edit.write_text(f'(murmur (version 1) (rate 8000) (channels 1) '
                           f'(source field (path "{budget_source.name}")) {masks} {clips})')
    oversized = run("explain-range", budget_edit, 0, 1600, ok=False)
    assert "budget" in oversized.stderr and oversized.stdout == ""
    budget_browser = subprocess.run(
        ["node", "-e", """const m=require('./src/murmur/assets/review-core.js');
const plan=JSON.parse(require('fs').readFileSync(0,'utf8'));
try { m.rangePreview(plan,0,1600); throw new Error('accepted oversized report'); }
catch(e) { if(!(e instanceof RangeError) || !/row budget/.test(e.message)) throw e; }
"""], input=run("plan", budget_edit).stdout, text=True, capture_output=True,
        cwd=ROOT, check=True, timeout=40)
    assert not budget_browser.stdout
    print("browser/native range parity: 21 literal selections, two sources, shared row budget")
    print("range provenance: 21 literal selections, 9 invalid bounds, row budget, three sample-rate pairs")
    run("render", document, base / "normal")
    run("render", document, base / "normal", ok=False)
    manifest = base / "normal/manifest.mur"
    saved_manifest = base / "saved-manifest.mur"
    manifest.rename(saved_manifest)
    manifest.symlink_to(saved_manifest)
    result = run("verify", base / "normal", ok=False)
    assert "bundle" in result.stderr
    manifest.unlink()
    saved_manifest.rename(manifest)

    for name, options in [
        ("a", ["--float", "--bits", "16"]),
        ("b", ["--bits", "16", "--float"]),
    ]:
        result = run("render", document, base / name, *options, ok=False)
        assert "format" in result.stderr and not (base / name).exists()
    for options in [
        ("--bits", "q"),
        ("--block-size", "0"),
        ("--what",),
        ("--bits",),
        ("--bits", "16", "--bits", "24"),
    ]:
        run("render", document, base / "bad", *options, ok=False)
        assert not (base / "bad").exists()
    target = base / "dangling"
    target.symlink_to(base / "missing")
    run("render", document, target, ok=False)
    assert target.is_symlink()
    for body in [b"\xff\xfe\x00", b'#.(system "x")', b"()", b"(murmur (version 1))"]:
        (base / "bad.mur").write_bytes(body)
        run("plan", base / "bad.mur", ok=False)
    labels = base / "labels.tsv"
    labels.write_text("0.001\t0.01\tprivate transcript\n")
    patch = base / "patch.mur"
    patch.write_text(run("labels", document, "recording", labels).stdout)
    assert "private transcript" not in patch.read_text()
    run("apply-patch", document, patch, base / "next.mur")
    assert document.read_bytes() == original
    run("render", base / "next.mur", base / "patched")
    raw = hashlib.sha256(source.read_bytes()).hexdigest()
    for f in (base / "patched").iterdir():
        assert raw.encode() not in f.read_bytes()
print(
    "commands: init, errors, option ordering, patch application, and destination ownership passed"
)

(ROOT / "build" / "commands.json").write_text(
    json.dumps(
        {
            "status": "passed",
            "checks": [
                "init",
                "errors",
                "option ordering",
                "patch application",
                "destination ownership",
                "range provenance",
            ],
        },
        indent=2,
    )
    + "\n"
)
