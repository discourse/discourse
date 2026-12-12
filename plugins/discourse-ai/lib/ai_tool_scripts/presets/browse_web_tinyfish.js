/* eslint-disable no-undef, no-unused-vars */
let url;

function invoke(params) {
  url = params.url;
  const apiKey = secrets.get("tinyfish_api_key");

  const result = http.post("https://api.fetch.tinyfish.ai", {
    headers: { "X-API-Key": apiKey, "Content-Type": "application/json" },
    body: JSON.stringify({ urls: [url], format: "markdown" }),
  });

  if (result.status === 401 || result.status === 403) {
    return { error: "TinyFish rejected the API key" };
  }
  if (result.status !== 200) {
    return { error: `TinyFish fetch failed with status ${result.status}` };
  }

  let data;
  try {
    data = JSON.parse(result.body);
  } catch (e) {
    return { error: "TinyFish fetch returned an unreadable response" };
  }
  const page = (data.results || [])[0];
  if (!page) {
    const failure = (data.errors || [])[0];
    return {
      error: `Could not read ${url}: ${failure ? failure.error : "no content returned"}`,
    };
  }

  const header = page.title ? `# ${page.title}\n\n` : "";
  // truncates to 15000 tokens
  return llm.truncate(header + (page.text || ""), 15000);
}

function details() {
  return "Read: " + url;
}
