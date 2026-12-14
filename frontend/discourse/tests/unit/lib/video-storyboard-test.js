import { module, test } from "qunit";
import {
  findStoryboardCue,
  formatVideoDuration,
  parseStoryboardVtt,
  parseTimestampHash,
  resolveStoryboardImageUrl,
} from "discourse/lib/video-storyboard";

const VTT_URL =
  "https://cdn.example.com/videos/ab/tok/storyboard.vtt?token=abc&exp=999";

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
      "",
      "00:00:10.000 --> 00:00:15.000",
      "sprite_0.jpg#xywh=320,0,160,90",
    ].join("\n");

    const cues = parseStoryboardVtt(vtt, VTT_URL);

    assert.strictEqual(cues.length, 3, "parses every cue");
    assert.deepEqual(
      cues.map((cue) => [cue.start, cue.end]),
      [
        [0, 5],
        [5, 10],
        [10, 15],
      ],
      "reads both ends of each cue"
    );
    assert.strictEqual(
      cues[0].url,
      "https://cdn.example.com/videos/ab/tok/sprite_0.jpg?token=abc&exp=999",
      "carries the signed query over to the sprite"
    );
    assert.deepEqual(
      findStoryboardCue(cues, 2).rect,
      { x: 0, y: 0, w: 160, h: 90 },
      "finds the first cue"
    );
    assert.deepEqual(
      findStoryboardCue(cues, 7.2).rect,
      { x: 160, y: 0, w: 160, h: 90 },
      "finds a middle cue"
    );
    assert.deepEqual(
      findStoryboardCue(cues, 5).rect,
      { x: 160, y: 0, w: 160, h: 90 },
      "a boundary belongs to the cue that starts there"
    );

    const offsetCues = [
      { start: 2, end: 5, rect: { x: 0, y: 0, w: 160, h: 90 } },
    ];
    assert.strictEqual(
      findStoryboardCue(offsetCues, 0),
      offsetCues[0],
      "clamps to the first cue before cues[0].start"
    );
  });

  test("does not send the signed query to a sprite on another origin", function (assert) {
    const { url } = resolveStoryboardImageUrl(
      VTT_URL,
      "https://evil.example.org/sprite.jpg#xywh=0,0,160,90"
    );

    assert.strictEqual(url, null, "rejects the sprite");
    assert.deepEqual(
      parseStoryboardVtt(
        "WEBVTT\n\n00:00:00.000 --> 00:00:05.000\nhttps://evil.example.org/s.jpg",
        VTT_URL
      ),
      [],
      "drops the cue"
    );
  });

  test("encodes characters that would end a CSS url()", function (assert) {
    const { url } = resolveStoryboardImageUrl(
      VTT_URL,
      "sprite');background:url('x.jpg"
    );

    assert.false(/['()]/.test(url), "leaves no quote or parenthesis");
  });

  test("formats durations and parses timestamp hashes", function (assert) {
    assert.strictEqual(formatVideoDuration(65_000, true), "1:05");
    assert.strictEqual(formatVideoDuration(3_661_000, true), "1:01:01");
    assert.strictEqual(parseTimestampHash("#t=83"), 83);
    assert.strictEqual(parseTimestampHash("#t=12.5"), 12.5);
    assert.strictEqual(parseTimestampHash("#heading"), null);
  });
});
