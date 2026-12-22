/* eslint-disable no-undef, no-unused-vars */
let lastQuery;
let resultCount = 0;

function invoke(params) {
  lastQuery = params.query;
  const apiKey = secrets.get("tinyfish_api_key");

  const result = http.get(
    `https://api.search.tinyfish.ai/?query=${encodeURIComponent(params.query)}`,
    { headers: { "X-API-Key": apiKey, Accept: "application/json" } }
  );

  if (result.status === 401) {
    return { error: "TinyFish rejected the API key" };
  }
  if (result.status === 402) {
    return { error: "The TinyFish account has no balance left" };
  }
  if (result.status === 429) {
    return { error: "TinyFish search is rate limited, try again shortly" };
  }
  if (result.status !== 200) {
    return { error: `TinyFish search failed with status ${result.status}` };
  }

  let data;
  try {
    data = JSON.parse(result.body);
  } catch (e) {
    return { error: "TinyFish search returned an unreadable response" };
  }
  const results = (data.results || [])
    .filter((item) => item.url)
    .slice(0, 10)
    .map((item) => ({
      title: item.title,
      url: item.url,
      snippet: llm.truncate(item.snippet || "", 120),
    }));

  resultCount = results.length;
  return { query: params.query, results };
}

function details() {
  return `Searched: ${lastQuery} (${resultCount} results)`;
}
