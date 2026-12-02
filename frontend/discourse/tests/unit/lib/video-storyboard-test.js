import { module, test } from "qunit";
import {
  findStoryboardCue,
  formatVideoDuration,
  parseStoryboardVtt,
  parseTimestampHash,
} from "discourse/lib/video-storyboard";

module("Unit | Utility | video-storyboard", function () {
  test("parses WebVTT storyboard cues and preserves signed query params on sprites", function (assert) {
    const vtt = [
      "WEBVTT",
      "",
      "00:00:00.000 --> 00:00:05.000",
      "sprite_0.jpg#xywh=0,0,160,90",
      "",
      "00:00:05.000 --> 00:00:10.000",
      "sprite_0.jpg#xywh=160,0,160,90",
    ].join("\n");

    const cues = parseStoryboardVtt(
      vtt,
      "https://cdn.example.com/videos/ab/tok/storyboard.vtt?token=abc&exp=999"
    );

    assert.strictEqual(cues.length, 2);
    assert.strictEqual(
      cues[0].url,
      "https://cdn.example.com/videos/ab/tok/sprite_0.jpg?token=abc&exp=999"
    );
    assert.deepEqual(cues[0].rect, { x: 0, y: 0, w: 160, h: 90 });

    const cueAt7 = findStoryboardCue(cues, 7.2);
    assert.deepEqual(cueAt7.rect, { x: 160, y: 0, w: 160, h: 90 });
  });

  test("formats durations and parses timestamp hashes", function (assert) {
    assert.strictEqual(formatVideoDuration(65_000, true), "1:05");
    assert.strictEqual(formatVideoDuration(3_661_000, true), "1:01:01");
    assert.strictEqual(parseTimestampHash("#t=83"), 83);
    assert.strictEqual(parseTimestampHash("#t=12.5"), 12.5);
    assert.strictEqual(parseTimestampHash("#heading"), null);
  });
});
