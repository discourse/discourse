import { module, test } from "qunit";
import {
  formatAiUsagePeriodLabel,
  normalizeAiUsageTimeSeriesData,
} from "discourse/plugins/discourse-ai/discourse/lib/ai-usage-time-series";

module("Unit | Lib | ai-usage-time-series", function () {
  test("normalizes around server data without clamping", function (assert) {
    const rows = [
      {
        period: "2026-06-15T10:00:00Z",
        total_tokens: 100,
        total_cache_read_tokens: 0,
        total_cache_write_tokens: 0,
        total_request_tokens: 75,
        total_response_tokens: 25,
      },
      {
        period: "2026-06-15T13:00:00Z",
        total_tokens: 200,
        total_cache_read_tokens: 0,
        total_cache_write_tokens: 0,
        total_request_tokens: 150,
        total_response_tokens: 50,
      },
    ];

    const normalized = normalizeAiUsageTimeSeriesData(rows, "hour", {
      start: "2026-06-15T12:00:00Z",
      end: "2026-06-15T14:00:00Z",
    });

    assert.strictEqual(
      moment.utc(normalized[0].period).format("HH:00"),
      "10:00",
      "starts at the earliest server row, even when it is before the selected range"
    );
    assert.strictEqual(
      normalized[0].total_tokens,
      100,
      "keeps the server row that would otherwise be clamped"
    );
    assert.strictEqual(
      moment.utc(normalized[normalized.length - 1].period).format("HH:00"),
      "14:00",
      "extends through the server-provided date range"
    );
  });

  test("extends a single server data point over the date range", function (assert) {
    const normalized = normalizeAiUsageTimeSeriesData(
      [
        {
          period: "2026-06-15T13:00:00Z",
          total_tokens: 200,
          total_cache_read_tokens: 0,
          total_cache_write_tokens: 0,
          total_request_tokens: 150,
          total_response_tokens: 50,
        },
      ],
      "hour",
      {
        start: "2026-06-15T12:00:00Z",
        end: "2026-06-15T14:00:00Z",
      }
    );

    assert.deepEqual(
      normalized.map((row) => moment.utc(row.period).format("HH:00")),
      ["12:00", "13:00", "14:00"],
      "uses the server date range to avoid a one-point chart"
    );
    assert.deepEqual(
      normalized.map((row) => row.total_tokens),
      [0, 200, 0],
      "fills missing periods without dropping the server data point"
    );
  });

  test("pads a one-bucket server range", function (assert) {
    const normalized = normalizeAiUsageTimeSeriesData(
      [
        {
          period: "2026-06-15T13:00:00Z",
          total_tokens: 200,
          total_cache_read_tokens: 0,
          total_cache_write_tokens: 0,
          total_request_tokens: 150,
          total_response_tokens: 50,
        },
      ],
      "hour",
      {
        start: "2026-06-15T13:00:00Z",
        end: "2026-06-15T13:00:00Z",
      }
    );

    assert.deepEqual(
      normalized.map((row) => moment.utc(row.period).format("HH:00")),
      ["12:00", "13:00", "14:00"],
      "extends around a single returned bucket"
    );
    assert.deepEqual(
      normalized.map((row) => row.total_tokens),
      [0, 200, 0],
      "keeps the returned bucket visible"
    );
  });

  test("preserves today's UTC day bucket for negative-offset date ranges", function (assert) {
    const normalized = normalizeAiUsageTimeSeriesData(
      [
        {
          period: "2026-12-29T00:00:00.000Z",
          total_tokens: 300,
          total_cache_read_tokens: 0,
          total_cache_write_tokens: 0,
          total_request_tokens: 200,
          total_response_tokens: 100,
        },
      ],
      "day",
      {
        start: "2026-12-27T13:00:00-05:00",
        end: "2026-12-29T13:00:00-05:00",
      }
    );

    const last = normalized.at(-1);
    assert.deepEqual(
      normalized.map((row) => moment.utc(row.period).format("YYYY-MM-DD")),
      ["2026-12-27", "2026-12-28", "2026-12-29"],
      "includes the UTC day for today"
    );
    assert.strictEqual(
      last.total_tokens,
      300,
      "keeps today's token count on today's bucket"
    );
    assert.strictEqual(
      formatAiUsagePeriodLabel(last.period, "day"),
      "29-Dec",
      "formats day labels in UTC"
    );
  });

  test("preserves UTC month buckets for negative-offset date ranges", function (assert) {
    const normalized = normalizeAiUsageTimeSeriesData(
      [
        {
          period: "2026-12-01T00:00:00.000Z",
          total_tokens: 500,
          total_cache_read_tokens: 0,
          total_cache_write_tokens: 0,
          total_request_tokens: 350,
          total_response_tokens: 150,
        },
      ],
      "month",
      {
        start: "2026-10-01T13:00:00-05:00",
        end: "2026-12-29T13:00:00-05:00",
      }
    );

    const last = normalized.at(-1);
    assert.deepEqual(
      normalized.map((row) => moment.utc(row.period).format("YYYY-MM")),
      ["2026-10", "2026-11", "2026-12"],
      "preserves the UTC month bucket"
    );
    assert.strictEqual(
      last.total_tokens,
      500,
      "keeps the month's token count on December"
    );
    assert.strictEqual(
      formatAiUsagePeriodLabel(last.period, "month"),
      "Dec-26",
      "formats month labels in UTC"
    );
  });

  test("aligns hourly buckets to the start of the hour", function (assert) {
    const normalized = normalizeAiUsageTimeSeriesData(
      [
        {
          period: "2026-06-15T14:00:00Z",
          total_tokens: 120,
          total_cache_read_tokens: 0,
          total_cache_write_tokens: 0,
          total_request_tokens: 80,
          total_response_tokens: 40,
        },
      ],
      "hour",
      {
        start: "2026-06-15T12:30:00Z",
        end: "2026-06-15T14:15:00Z",
      }
    );

    assert.deepEqual(
      normalized.map((row) => moment.utc(row.period).format("HH:00")),
      ["12:00", "13:00", "14:00"],
      "includes the hour bucket containing endDate"
    );
    assert.strictEqual(
      normalized.at(-1).total_tokens,
      120,
      "keeps the 14:00 row instead of dropping it"
    );
  });
});
