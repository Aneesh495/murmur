"use strict";
const assert = require("node:assert/strict");
const { readFileSync } = require("node:fs");
const { join } = require("node:path");
const test = require("node:test");
const { runInNewContext } = require("node:vm");
const MurmurCore = require("../src/murmur/assets/review-core.js");
const script = readFileSync(join(__dirname, "../src/murmur/assets/review.js"), "utf8");

function openReview() {
  function element() {
    const handlers = new Map();
    return {
      value: "",
      textContent: "",
      style: {},
      paused: true,
      ended: false,
      get valueAsNumber() { return this.value === "" ? NaN : Number(this.value); },
      append() {},
      replaceChildren() {},
      setAttribute() {},
      addEventListener(name, callback) { handlers.set(name, callback); },
      click() { handlers.get("click")?.(); },
      emit(name, event) { return handlers.get(name)?.(event); },
      setPointerCapture() {},
      releasePointerCapture() {},
      getBoundingClientRect() { return { left: 0, width: 320, height: 100 }; },
      getContext() {
        return {
          setTransform() {}, clearRect() {}, beginPath() {}, moveTo() {},
          lineTo() {}, stroke() {}, fillRect() {}, fillText() {}, fill() {},
        };
      },
    };
  }
  const elements = new Map();
  const $ = (id) => {
    if (!elements.has(id)) elements.set(id, element());
    return elements.get(id);
  };
  $("review-data").textContent = JSON.stringify({
    plan: {
      rate: 1000, frames: 2000, channels: 1, markers: [],
      sources: [{ id: "fixture", rate: 1000, redactions: [] }],
      clips: [{ id: "clip", source: "fixture", at: 0, frames: 2000,
        sourceStart: 0, sourceEnd: 2000, redactions: [] }],
    },
    analysis: { audio: { waveform: [[]], channels: [] }, silenceSuggestions: [] },
  });
  runInNewContext(script, {
    document: { getElementById: $, createElement: element, addEventListener() {} },
    window: {}, ResizeObserver: class { observe() {} }, MurmurCore,
  });
  return $;
}

test("blank start does not select from zero or enable patch export", () => {
  const $ = openReview();
  $("selection-end").value = "0.5";
  $("set-selection").click();
  assert.equal($("selection").textContent, "No selection");
  assert.equal($("patch").disabled, true);
  assert.match($("selection-status").textContent, /Enter a positive range/);

  $("selection-start").value = "0";
  $("set-selection").click();
  assert.equal($("selection").textContent, "00:00.000 / 00:00.500");
  assert.equal($("patch").disabled, false);

  $("selection-start").value = "0.25";
  $("selection-end").value = "";
  $("set-selection").click();
  assert.equal($("selection").textContent, "00:00.000 / 00:00.500");
  assert.match($("selection-status").textContent, /Enter a positive range/);
});

test("reset clears the selection controls and disables patch export", () => {
  const $ = openReview();
  $("selection-start").value = "0";
  $("selection-end").value = "0.5";
  $("set-selection").click();
  assert.equal($("patch").disabled, false);
  $("reset").click();
  assert.equal($("selection").textContent, "No selection");
  assert.equal($("selection-start").value, "");
  assert.equal($("selection-end").value, "");
  assert.equal($("patch").disabled, true);
  assert.equal($("selection-status").textContent, "");
});

test("enabling loop starts at the selected range when the playhead is outside", () => {
  const $ = openReview();
  $("selection-start").value = "0.5";
  $("selection-end").value = "1";
  $("set-selection").click();

  for (const at of [0.1, 1, 1.5]) {
    $("audio").currentTime = at;
    $("loop").click();
    assert.equal($("audio").currentTime, 0.5);
    $("loop").click();
  }

  $("audio").currentTime = 0.75;
  $("loop").click();
  assert.equal($("audio").currentTime, 0.75);
});

test("a canceled waveform drag never replaces the committed patch range", () => {
  const $ = openReview();
  $("selection-start").value = "0";
  $("selection-end").value = "0.5";
  $("set-selection").click();
  const wave = $("wave");
  wave.emit("pointerdown", { pointerId: 7, button: 0, clientX: 160, shiftKey: true });
  wave.emit("pointermove", { pointerId: 7, clientX: 224 });
  const during = $("selection").textContent;
  wave.emit("pointercancel", { pointerId: 7 });
  assert.equal($("selection").textContent, "00:00.000 / 00:00.500");
  assert.equal(during, "00:00.000 / 00:00.500");
  assert.equal($("selection-start").valueAsNumber, 0);
  assert.equal($("patch").disabled, false);
});

test("a completed waveform drag commits once using the final pointer position", () => {
  const $ = openReview();
  const wave = $("wave");
  wave.emit("pointerdown", { pointerId: 7, button: 0, clientX: 160, shiftKey: true });
  wave.emit("pointermove", { pointerId: 7, clientX: 200 });
  assert.equal($("patch").disabled, true);
  wave.emit("pointerup", { pointerId: 7, clientX: 224 });
  assert.equal($("selection").textContent, "00:01.000 / 00:01.400");
  assert.equal($("patch").disabled, false);
});

test("reset during a waveform drag cannot recreate a patch selection", () => {
  const $ = openReview();
  const wave = $("wave");
  const released = [];
  wave.hasPointerCapture = (id) => id === 7;
  wave.releasePointerCapture = (id) => released.push(id);
  wave.emit("pointerdown", { pointerId: 7, button: 0, clientX: 100, shiftKey: true });
  wave.emit("pointermove", { pointerId: 7, clientX: 200 });
  $("reset").click();
  wave.emit("pointerup", { pointerId: 7, clientX: 220 });
  assert.deepEqual(released, [7]);
  assert.equal($("selection").textContent, "No selection");
  assert.equal($("patch").disabled, true);

  wave.emit("pointerdown", { pointerId: 8, button: 0, clientX: 80, shiftKey: true });
  wave.emit("pointerup", { pointerId: 8, clientX: 160 });
  assert.equal($("selection").textContent, "00:00.500 / 00:01.000");
  assert.equal($("patch").disabled, false);
});

test("secondary mouse presses do not seek or arm a patch range", () => {
  const $ = openReview();
  const wave = $("wave");
  const captured = [];
  wave.setPointerCapture = (id) => captured.push(id);
  $("audio").currentTime = 0.25;
  wave.emit("pointerdown", { pointerId: 7, button: 2, clientX: 160, shiftKey: false });
  assert.equal($("audio").currentTime, 0.25);
  wave.emit("pointerdown", { pointerId: 8, button: 1, clientX: 80, shiftKey: true });
  wave.emit("pointerup", { pointerId: 8, button: 1, clientX: 160 });
  assert.deepEqual(captured, []);
  assert.equal($("patch").disabled, true);

  wave.emit("pointerdown", { pointerId: 9, button: 0, clientX: 80, shiftKey: true });
  wave.emit("pointerup", { pointerId: 9, button: 0, clientX: 160 });
  assert.deepEqual(captured, [9]);
  assert.equal($("selection").textContent, "00:00.500 / 00:01.000");
  assert.equal($("patch").disabled, false);
});

test("changing a selection moves an active loop back into its new range", () => {
  const $ = openReview();
  $("selection-start").value = "0";
  $("selection-end").value = "0.5";
  $("set-selection").click();
  $("loop").click();
  $("audio").currentTime = 0.25;
  $("selection-start").value = "1";
  $("selection-end").value = "1.5";
  $("set-selection").click();
  assert.equal($("audio").currentTime, 1);
  $("audio").currentTime = 1.25;
  $("selection-start").value = "1.1";
  $("selection-end").value = "1.4";
  $("set-selection").click();
  assert.equal($("audio").currentTime, 1.25);
});


test("the native end event restarts an active selection that reaches the end", async () => {
  const $ = openReview();
  const audio = $("audio");
  const restarted = [];
  audio.play = async () => { restarted.push(audio.currentTime); };
  $("selection-start").value = "1.5";
  $("selection-end").value = "2";
  $("set-selection").click();
  $("loop").click();
  audio.currentTime = 2;
  audio.ended = true;
  await audio.emit("ended");
  assert.deepEqual(restarted, [1.5]);
});

test("native end leaves playback stopped without an active loop", async () => {
  const $ = openReview();
  const audio = $("audio");
  audio.play = async () => assert.fail("playback was restarted");
  audio.currentTime = 2;
  audio.ended = true;
  await audio.emit("ended");
  assert.equal(audio.currentTime, 2);
});

test("a queued end event does not restart a recording that was already re-seeked", async () => {
  const $ = openReview();
  const audio = $("audio");
  audio.play = async () => assert.fail("stale end event restarted playback");
  $("selection-start").value = "1.5";
  $("selection-end").value = "2";
  $("set-selection").click();
  $("loop").click();
  audio.currentTime = 1.75;
  audio.ended = false;
  await audio.emit("ended");
  assert.equal(audio.currentTime, 1.75);
});

test("selection inputs preserve precise endpoints on repeated Set selection", () => {
  const $ = openReview();
  const start = 0.50000049, end = 0.70000049;
  $("selection-start").value = String(start);
  $("selection-end").value = String(end);
  $("set-selection").click();
  assert.equal($("selection-start").valueAsNumber, start);
  assert.equal($("selection-end").valueAsNumber, end);
  $("set-selection").click();
  assert.equal($("selection-start").valueAsNumber, start);
  assert.equal($("selection-end").valueAsNumber, end);
  assert.equal($("patch").disabled, false);
});

test("a single sample selection at exact frame times is accepted", () => {
  const $ = openReview();
  $("selection-start").value = String(8 / 1000);
  $("selection-end").value = String(9 / 1000);
  $("set-selection").click();
  assert.equal($("selection").textContent, "00:00.008 / 00:00.009");
  assert.equal($("patch").disabled, false);
  $("selection-end").value = String(8.99 / 1000);
  $("set-selection").click();
  assert.match($("selection-status").textContent, /Enter a positive range/);
});
