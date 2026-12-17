import { setupTest } from "ember-qunit";
import { registerEmoji } from "pretty-text/emoji";
import { IMAGE_VERSION as v } from "pretty-text/emoji/version";
import {
  applyCachedInlineOnebox,
  deleteCachedInlineOnebox,
} from "pretty-text/inline-oneboxer";
import { resetLocalCache, setLocalCache } from "pretty-text/oneboxer-cache";
import QUnit, { module, test } from "qunit";
import { deepMerge } from "discourse/lib/object";
import DiscourseMarkdownIt from "discourse-markdown-it";
import {
  extractDataAttribute,
  unhoistForCooked,
} from "discourse-markdown-it/engine";
import { QUOTATION_MARKS } from "discourse-markdown-it/features/bbcode-block";

const rawOpts = {
  siteSettings: {
    enable_emoji: true,
    enable_emoji_shortcuts: true,
    enable_mentions: true,
    emoji_set: "twitter",
    external_emoji_url: "",
    highlighted_languages: "json|ruby|javascript|xml",
    default_code_lang: "auto",
    enable_markdown_linkify: true,
    markdown_linkify_tlds: "com",
    display_name_on_posts: false,
    prioritize_username_in_ux: true,
  },
  getURL: (url) => url,
};

function build(options = rawOpts) {
  return DiscourseMarkdownIt.withDefaultFeatures().withOptions(options);
}

QUnit.assert.cooked = function (input, expected, message) {
  const actual = build().cook(input);
  this.pushResult({
    result: actual === expected.replace(/\/>/g, ">"),
    actual,
    expected,
    message,
  });
};

QUnit.assert.cookedOptions = function (input, opts, expected, message) {
  const merged = deepMerge({}, rawOpts, opts);
  const actual = build(merged).cook(input);
  this.pushResult({
    result: actual === expected,
    actual,
    expected,
    message,
  });
};

QUnit.assert.cookedPara = function (input, expected, message) {
  QUnit.assert.cooked(input, `<p>${expected}</p>`, message);
};

module("Unit | Utility | pretty-text", function (hooks) {
  setupTest(hooks);

  test("buildOptions", function (assert) {
    assert.true(
      build({ siteSettings: { enable_emoji: true } }).options.discourse.features
        .emoji,
      "emoji enabled"
    );
    assert.false(
      build({ siteSettings: { enable_emoji: false } }).options.discourse
        .features.emoji,
      "emoji disabled"
    );
    assert.deepEqual(
      build({ siteSettings: { allowed_iframes: "https://example.com/" } })
        .options.discourse.allowedIframes,
      ["https://example.com/"],
      "doesn't filter out valid urls"
    );
    assert.deepEqual(
      build({ siteSettings: { allowed_iframes: "https://example.com" } })
        .options.discourse.allowedIframes,
      [],
      "filters out invalid urls. Requires 3 slashes"
    );
  });

  test("basic cooking", function (assert) {
    assert.cooked("hello", "<p>hello</p>", "surrounds text with paragraphs");
    assert.cooked("**evil**", "<p><strong>evil</strong></p>", "bolds text");
    assert.cooked("__bold__", "<p><strong>bold</strong></p>", "bolds text");
    assert.cooked("*trout*", "<p><em>trout</em></p>", "italicizes text");
    assert.cooked("_trout_", "<p><em>trout</em></p>", "italicizes text");
    assert.cooked(
      "***hello***",
      "<p><em><strong>hello</strong></em></p>",
      "can do bold and italics at once"
    );
    assert.cooked(
      "word_with_underscores",
      "<p>word_with_underscores</p>",
      "doesn't do intraword italics"
    );
    assert.cooked(
      "common/_special_font_face.html.erb",
      "<p>common/_special_font_face.html.erb</p>",
      "doesn't intraword with a slash"
    );
    assert.cooked(
      "hello \\*evil\\*",
      "<p>hello *evil*</p>",
      "supports escaping of asterisks"
    );
    assert.cooked(
      "hello \\_evil\\_",
      "<p>hello _evil_</p>",
      "supports escaping of italics"
    );
    assert.cooked(
      "brussels sprouts are *awful*.",
      "<p>brussels sprouts are <em>awful</em>.</p>",
      "doesn't swallow periods"
    );
  });

  test("Nested bold and italics", function (assert) {
    assert.cooked(
      "*this is italic **with some bold** inside*",
      "<p><em>this is italic <strong>with some bold</strong> inside</em></p>",
      "handles nested bold in italics"
    );
  });

  test("Traditional Line Breaks", function (assert) {
    const input = "1\n2\n3";
    assert.cooked(
      input,
      "<p>1<br>\n2<br>\n3</p>",
      "automatically handles trivial newlines"
    );
    assert.cookedOptions(
      input,
      { siteSettings: { traditional_markdown_linebreaks: true } },
      "<p>1\n2\n3</p>"
    );
  });

  test("Unbalanced underscores", function (assert) {
    assert.cooked(
      "[evil_trout][1] hello_\n\n[1]: http://eviltrout.com",
      '<p><a href="http://eviltrout.com">evil_trout</a> hello_</p>'
    );
  });

  test("Line Breaks", function (assert) {
    assert.cooked(
      "[] first choice\n[] second choice",
      "<p>[] first choice<br>\n[] second choice</p>",
      "handles new lines correctly with [] options"
    );

    // note this is a change from previous engine but is correct
    // we have an html block and behavior is defined per common mark
    // spec
    // ole engine would wrap trout in a <p>
    assert.cooked(
      "<blockquote>evil</blockquote>\ntrout",
      "<blockquote>evil</blockquote>\ntrout",
      "doesn't insert <br> after blockquotes"
    );

    assert.cooked(
      "leading<blockquote>evil</blockquote>\ntrout",
      "<p>leading<blockquote>evil</blockquote><br>\ntrout</p>",
      "doesn't insert <br> after blockquotes with leading text"
    );
  });

  test("Paragraphs for HTML", function (assert) {
    assert.cooked(
      "<div>hello world</div>",
      "<div>hello world</div>",
      "doesn't surround <div> with paragraphs"
    );
    assert.cooked(
      "<p>hello world</p>",
      "<p>hello world</p>",
      "doesn't surround <p> with paragraphs"
    );
    assert.cooked(
      "<i>hello world</i>",
      "<p><i>hello world</i></p>",
      "surrounds inline <i> html tags with paragraphs"
    );
    assert.cooked(
      "<b>hello world</b>",
      "<p><b>hello world</b></p>",
      "surrounds inline <b> html tags with paragraphs"
    );
  });

  test("Links", function (assert) {
    assert.cooked(
      "EvilTrout: http://eviltrout.com",
      '<p>EvilTrout: <a href="http://eviltrout.com">http://eviltrout.com</a></p>',
      "autolinks a URL"
    );

    const link = "http://www.youtube.com/watch?v=1MrpeBRkM5A";

    assert.cooked(
      `Youtube: ${link}`,
      `<p>Youtube: <a href="${link}" class="inline-onebox-loading">${link}</a></p>`,
      "allows links to contain query params"
    );

    try {
      applyCachedInlineOnebox(link, {});

      assert.cooked(
        `Youtube: ${link}`,
        `<p>Youtube: <a href="${link}">${link}</a></p>`
      );
    } finally {
      deleteCachedInlineOnebox(link);
    }

    assert.cooked(
      "Derpy: http://derp.com?__test=1",
      `<p>Derpy: <a href="http://derp.com?__test=1" class="inline-onebox-loading">http://derp.com?__test=1</a></p>`,
      "works with double underscores in urls"
    );

    assert.cooked(
      "Atwood: www.codinghorror.com",
      '<p>Atwood: <a href="http://www.codinghorror.com">www.codinghorror.com</a></p>',
      "autolinks something that begins with www"
    );

    assert.cooked(
      "Atwood: http://www.codinghorror.com",
      '<p>Atwood: <a href="http://www.codinghorror.com">http://www.codinghorror.com</a></p>',
      "autolinks a URL with http://www"
    );

    assert.cooked(
      "EvilTrout: http://eviltrout.com hello",
      '<p>EvilTrout: <a href="http://eviltrout.com">http://eviltrout.com</a> hello</p>',
      "autolinks with trailing text"
    );

    assert.cooked(
      "here is [an example](http://twitter.com)",
      '<p>here is <a href="http://twitter.com">an example</a></p>',
      "supports markdown style links"
    );

    assert.cooked(
      "Batman: http://en.wikipedia.org/wiki/The_Dark_Knight_(film)",
      `<p>Batman: <a href="http://en.wikipedia.org/wiki/The_Dark_Knight_(film)" class="inline-onebox-loading">http://en.wikipedia.org/wiki/The_Dark_Knight_(film)</a></p>`,
      "autolinks a URL with parentheses (like Wikipedia)"
    );

    assert.cooked(
      "Here's a tweet:\nhttps://twitter.com/evil_trout/status/345954894420787200",
      '<p>Here\'s a tweet:<br>\n<a href="https://twitter.com/evil_trout/status/345954894420787200" class="onebox" target="_blank">https://twitter.com/evil_trout/status/345954894420787200</a></p>',
      "doesn't strip the new line"
    );

    assert.cooked(
      "1. View @eviltrout's profile here: http://meta.discourse.org/u/eviltrout/activity<br/>next line.",
      `<ol>\n<li>View <span class="mention">@eviltrout</span>\'s profile here: <a href="http://meta.discourse.org/u/eviltrout/activity" class="inline-onebox-loading">http://meta.discourse.org/u/eviltrout/activity</a><br>next line.</li>\n</ol>`,
      "allows autolinking within a list without inserting a paragraph"
    );

    assert.cooked(
      "[3]: http://eviltrout.com",
      "",
      "doesn't autolink markdown link references"
    );

    assert.cooked(
      "[]: http://eviltrout.com",
      '<p>[]: <a href="http://eviltrout.com">http://eviltrout.com</a></p>',
      "doesn't accept empty link references"
    );

    assert.cooked(
      "[b]label[/b]: description",
      '<p><span class="bbcode-b">label</span>: description</p>',
      "doesn't accept BBCode as link references"
    );

    assert.cooked(
      "http://discourse.org and http://discourse.org/another_url and http://www.imdb.com/name/nm2225369",
      '<p><a href="http://discourse.org">http://discourse.org</a> and ' +
        `<a href="http://discourse.org/another_url" class="inline-onebox-loading">http://discourse.org/another_url</a> and ` +
        `<a href="http://www.imdb.com/name/nm2225369" class="inline-onebox-loading">http://www.imdb.com/name/nm2225369</a></p>`,
      "allows multiple links on one line"
    );

    assert.cooked(
      "* [Evil Trout][1]\n\n[1]: http://eviltrout.com",
      '<ul>\n<li><a href="http://eviltrout.com">Evil Trout</a></li>\n</ul>',
      "allows markdown link references in a list"
    );

    assert.cooked(
      "User [MOD]: Hello!",
      "<p>User [MOD]: Hello!</p>",
      "does not consider references that are obviously not URLs"
    );

    assert.cooked(
      "<small>http://eviltrout.com</small>",
      '<p><small><a href="http://eviltrout.com">http://eviltrout.com</a></small></p>',
      "Links within HTML tags"
    );

    assert.cooked(
      "[http://google.com ... wat](http://discourse.org)",
      '<p><a href="http://discourse.org">http://google.com ... wat</a></p>',
      "supports links within links"
    );

    assert.cooked(
      "[http://google.com](http://discourse.org)",
      '<p><a href="http://discourse.org">http://google.com</a></p>',
      "supports markdown links where the name and link match"
    );

    assert.cooked(
      '[Link](http://www.example.com) (with an outer "description")',
      '<p><a href="http://www.example.com">Link</a> (with an outer &quot;description&quot;)</p>',
      "doesn't consume closing parens as part of the url"
    );

    assert.cooked(
      "A link inside parentheses (http://www.example.com)",
      '<p>A link inside parentheses (<a href="http://www.example.com">http://www.example.com</a>)</p>',
      "auto-links a url within parentheses"
    );

    assert.cooked(
      "[ul][1]\n\n[1]: http://eviltrout.com",
      '<p><a href="http://eviltrout.com">ul</a></p>',
      "can use `ul` as a link name"
    );
  });

  test("simple quotes", function (assert) {
    assert.cooked(
      "> nice!",
      "<blockquote>\n<p>nice!</p>\n</blockquote>",
      "supports simple quotes"
    );
    assert.cooked(
      " > nice!",
      "<blockquote>\n<p>nice!</p>\n</blockquote>",
      "allows quotes with preceding spaces"
    );
    assert.cooked(
      "> level 1\n> > level 2",
      "<blockquote>\n<p>level 1</p>\n<blockquote>\n<p>level 2</p>\n</blockquote>\n</blockquote>",
      "allows nesting of blockquotes"
    );
    assert.cooked(
      "> level 1\n>  > level 2",
      "<blockquote>\n<p>level 1</p>\n<blockquote>\n<p>level 2</p>\n</blockquote>\n</blockquote>",
      "allows nesting of blockquotes with spaces"
    );

    assert.cooked(
      "- hello\n\n  > world\n  > eviltrout",
      `<ul>
<li>
<p>hello</p>
<blockquote>
<p>world<br>
eviltrout</p>
</blockquote>
</li>
</ul>`,
      "allows quotes within a list"
    );

    assert.cooked(
      "- <p>eviltrout</p>",
      "<ul>\n<li>\n<p>eviltrout</p></li>\n</ul>",
      "allows paragraphs within a list"
    );

    assert.cooked(
      "  > indent 1\n  > indent 2",
      "<blockquote>\n<p>indent 1<br>\nindent 2</p>\n</blockquote>",
      "allow multiple spaces to indent"
    );
  });

  test("Quotes", function (assert) {
    assert.cookedOptions(
      '[quote="eviltrout, post: 1"]\na quote\n\nsecond line\n\nthird line\n[/quote]',
      { topicId: 2 },
      `<aside class=\"quote no-group\" data-username=\"eviltrout\" data-post=\"1\">
<div class=\"title\">
<div class=\"quote-controls\"></div>
 eviltrout:</div>
<blockquote>
<p>a quote</p>
<p>second line</p>
<p>third line</p>
</blockquote>
</aside>`,
      "works with multiple lines"
    );

    assert.cookedOptions(
      '[quote="bob, post:1"]\nmy quote\n[/quote]',
      { topicId: 2, lookupAvatar: function () {} },
      `<aside class=\"quote no-group\" data-username=\"bob\" data-post=\"1\">
<div class=\"title\">
<div class=\"quote-controls\"></div>
 bob:</div>
<blockquote>
<p>my quote</p>
</blockquote>
</aside>`,
      "includes no avatar if none is found"
    );

    assert.cooked(
      `[quote]\na\n\n[quote]\nb\n[/quote]\n[/quote]`,
      `<aside class=\"quote no-group\">
<blockquote>
<p>a</p>
<aside class=\"quote no-group\">
<blockquote>
<p>b</p>
</blockquote>
</aside>
</blockquote>
</aside>`,
      "handles nested quotes properly"
    );

    assert.cooked(
      `[b]hi[/b]\n[quote]\nx\n[/quote]\n\n> [quote]\n> y\n> [/quote]`,
      `<p><span class="bbcode-b">hi</span></p>
<aside class="quote no-group">
<blockquote>
<p>x</p>
</blockquote>
</aside>
<blockquote>
<aside class="quote no-group">
<blockquote>
<p>y</p>
</blockquote>
</aside>
</blockquote>`,
      "handles quotes nested inside blockquotes"
    );

    assert.cooked(
      `- [quote]\n  y\n  [/quote]\n- [quote]\n  z\n  [/quote]`,
      `<ul>
<li>
<aside class="quote no-group">
<blockquote>
<p>y</p>
</blockquote>
</aside>
</li>
<li>
<aside class="quote no-group">
<blockquote>
<p>z</p>
</blockquote>
</aside>
</li>
</ul>`,
      "handles quotes in separate list items"
    );

    assert.cookedOptions(
      `[quote="bob, post:1, topic:1"]\ntest quote\n[/quote]`,
      { lookupPrimaryUserGroupByPostNumber: () => "aUserGroup" },
      `<aside class="quote group-aUserGroup" data-username="bob" data-post="1" data-topic="1">
<div class="title">
<div class="quote-controls"></div>
 bob:</div>
<blockquote>
<p>test quote</p>
</blockquote>
</aside>`,
      "quote has group class"
    );

    assert.cooked(
      "[quote]\ntest\n[/quote]",
      '<aside class="quote no-group">\n<blockquote>\n<p>test</p>\n</blockquote>\n</aside>',
      "supports quotes without params"
    );

    assert.cooked(
      "[quote]\n*test*\n[/quote]",
      '<aside class="quote no-group">\n<blockquote>\n<p><em>test</em></p>\n</blockquote>\n</aside>',
      "doesn't insert a new line for italics"
    );

    assert.cooked(
      "[quote=,script='a'><script>alert('test');//':a]\n[/quote]",
      '<aside class="quote no-group">\n<blockquote></blockquote>\n</aside>',
      "will not create a script tag within an attribute"
    );

    assert.cooked(
      `<aside class="quote group-a&#32;pswp">x</aside>`,
      "<aside>x</aside>",
      "does not allow a character reference to smuggle extra quote classes"
    );
  });

  test("Incomplete quotes", function (assert) {
    assert.cookedOptions(
      '[quote=", post: 1"]\na quote\n[/quote]',
      { topicId: 2 },
      `<aside class=\"quote no-group\" data-post=\"1\">
<blockquote>
<p>a quote</p>
</blockquote>
</aside>`,
      "works with missing username"
    );
  });

  test("Mentions", function (assert) {
    assert.cooked(
      "Hello @sam",
      '<p>Hello <span class="mention">@sam</span></p>',
      "translates mentions to links"
    );

    assert.cooked(
      "[@codinghorror](https://twitter.com/codinghorror)",
      '<p><a href="https://twitter.com/codinghorror">@codinghorror</a></p>',
      "doesn't do mentions within links"
    );

    assert.cooked(
      "[@codinghorror](https://twitter.com/codinghorror)",
      '<p><a href="https://twitter.com/codinghorror">@codinghorror</a></p>',
      "doesn't do link mentions within links"
    );

    assert.cooked(
      "Hello @EvilTrout",
      '<p>Hello <span class="mention">@EvilTrout</span></p>',
      "adds a mention class"
    );

    assert.cooked(
      "robin@email.host",
      '<p><a href="mailto:robin@email.host">robin@email.host</a></p>',
      "allows any TLD for emails"
    );

    assert.cooked(
      "hanzo55@yahoo.com",
      '<p><a href="mailto:hanzo55@yahoo.com">hanzo55@yahoo.com</a></p>',
      "won't be affected by email addresses that have a number before the @ symbol"
    );

    assert.cooked(
      "@EvilTrout yo",
      '<p><span class="mention">@EvilTrout</span> yo</p>',
      "handles mentions at the beginning of a string"
    );

    assert.cooked(
      "yo\n@EvilTrout",
      '<p>yo<br>\n<span class="mention">@EvilTrout</span></p>',
      "handles mentions at the beginning of a new line"
    );

    assert.cooked(
      "`evil` @EvilTrout `trout`",
      '<p><code>evil</code> <span class="mention">@EvilTrout</span> <code>trout</code></p>',
      "deals correctly with multiple <code> blocks"
    );

    assert.cooked(
      "```\na @test\n```",
      '<pre><code class="lang-auto">a @test\n</code></pre>',
      "should not do mentions within a code block"
    );

    assert.cooked(
      "> foo bar baz @eviltrout",
      '<blockquote>\n<p>foo bar baz <span class="mention">@eviltrout</span></p>\n</blockquote>',
      "handles mentions in simple quotes"
    );

    assert.cooked(
      "> foo bar baz @eviltrout ohmagerd\nlook at this",
      '<blockquote>\n<p>foo bar baz <span class="mention">@eviltrout</span> ohmagerd<br>\nlook at this</p>\n</blockquote>',
      "does mentions properly with trailing text within a simple quote"
    );

    assert.cooked(
      "`code` is okay before @mention",
      '<p><code>code</code> is okay before <span class="mention">@mention</span></p>',
      "Does not mention in an inline code block"
    );

    assert.cooked(
      "@mention is okay before `code`",
      '<p><span class="mention">@mention</span> is okay before <code>code</code></p>',
      "Does not mention in an inline code block"
    );

    assert.cooked(
      "don't `@mention`",
      "<p>don't <code>@mention</code></p>",
      "Does not mention in an inline code block"
    );

    assert.cooked(
      "Yes `@this` should be code @eviltrout",
      '<p>Yes <code>@this</code> should be code <span class="mention">@eviltrout</span></p>',
      "Does not mention in an inline code block"
    );

    assert.cooked(
      "@eviltrout and `@eviltrout`",
      '<p><span class="mention">@eviltrout</span> and <code>@eviltrout</code></p>',
      "you can have a mention in an inline code block following a real mention"
    );

    assert.cooked(
      "1. this is  a list\n\n2. this is an @eviltrout mention\n",
      '<ol>\n<li>\n<p>this is  a list</p>\n</li>\n<li>\n<p>this is an <span class="mention">@eviltrout</span> mention</p>\n</li>\n</ol>',
      "mentions properly in a list"
    );

    assert.cooked(
      "Hello @foo/@bar",
      '<p>Hello <span class="mention">@foo</span>/<span class="mention">@bar</span></p>',
      "handles mentions separated by a slash"
    );

    assert.cooked(
      "<small>a @sam c</small>",
      '<p><small>a <span class="mention">@sam</span> c</small></p>',
      "allows mentions within HTML tags"
    );

    assert.cooked(
      "@_sam @1sam @ab-cd.123_ABC-xYz @sam1",
      '<p><span class="mention">@_sam</span> <span class="mention">@1sam</span> <span class="mention">@ab-cd.123_ABC-xYz</span> <span class="mention">@sam1</span></p>',
      "detects mentions of valid usernames"
    );

    assert.cooked(
      "@.sam @-sam @sam. @sam_ @sam-",
      '<p>@.sam @-sam <span class="mention">@sam</span>. <span class="mention">@sam</span>_ <span class="mention">@sam</span>-</p>',
      "does not detect mentions of invalid usernames"
    );

    assert.cookedOptions(
      "Hello @狮子",
      { siteSettings: { unicode_usernames: false } },
      "<p>Hello @狮子</p>",
      "does not detect mentions of Unicode usernames"
    );
  });

  test("Mentions - Unicode usernames enabled", function (assert) {
    assert.cookedOptions(
      "Hello @狮子",
      { siteSettings: { unicode_usernames: true } },
      '<p>Hello <span class="mention">@狮子</span></p>',
      "detects mentions of Unicode usernames"
    );

    assert.cookedOptions(
      "@狮子 @_狮子 @1狮子 @狮-ø.١٢٣_Ö-ழ் @狮子1",
      { siteSettings: { unicode_usernames: true } },
      '<p><span class="mention">@狮子</span> <span class="mention">@_狮子</span> <span class="mention">@1狮子</span> <span class="mention">@狮-ø.١٢٣_Ö-ழ்</span> <span class="mention">@狮子1</span></p>',
      "detects mentions of valid Unicode usernames"
    );

    assert.cookedOptions(
      "@.狮子 @-狮子 @狮子. @狮子_ @狮子-",
      { siteSettings: { unicode_usernames: true } },
      '<p>@.狮子 @-狮子 <span class="mention">@狮子</span>. <span class="mention">@狮子</span>_ <span class="mention">@狮子</span>-</p>',
      "does not detect mentions of invalid Unicode usernames"
    );
  });

  test("Mentions - disabled", function (assert) {
    assert.cookedOptions(
      "@eviltrout",
      { siteSettings: { enable_mentions: false } },
      "<p>@eviltrout</p>"
    );
  });

  test("Heading", function (assert) {
    assert.cooked(
      "**Bold**\n----------",
      '<h2><a name="bold-1" class="anchor" href="#bold-1" aria-label="Heading link"></a><strong>Bold</strong></h2>',
      "will bold the heading"
    );
  });

  test("Heading anchors are valid", function (assert) {
    assert.cooked(
      "# One\n\n# 1\n\n# $$",
      '<h1><a name="one-1" class="anchor" href="#one-1" aria-label="Heading link"></a>One</h1>\n' +
        '<h1><a name="h-1-2" class="anchor" href="#h-1-2" aria-label="Heading link"></a>1</h1>\n' +
        '<h1><a name="h-3" class="anchor" href="#h-3" aria-label="Heading link"></a>$$</h1>',
      "will bold the heading"
    );
  });

  test("Heading anchors with post id", function (assert) {
    assert.cookedOptions(
      "# 1\n\n# one",
      { postId: 1234 },
      '<h1><a name="p-1234-h-1-1" class="anchor" href="#p-1234-h-1-1" aria-label="Heading link"></a>1</h1>\n' +
        '<h1><a name="p-1234-one-2" class="anchor" href="#p-1234-one-2" aria-label="Heading link"></a>one</h1>'
    );
  });

  test("bold and italics", function (assert) {
    assert.cooked(
      'a "**hello**"',
      "<p>a &quot;<strong>hello</strong>&quot;</p>",
      "bolds in quotes"
    );
    assert.cooked(
      "(**hello**)",
      "<p>(<strong>hello</strong>)</p>",
      "bolds in parens"
    );
    assert.cooked(
      "**hello**\nworld",
      "<p><strong>hello</strong><br>\nworld</p>",
      "allows newline after bold"
    );
    assert.cooked(
      "**hello**\n**world**",
      "<p><strong>hello</strong><br>\n<strong>world</strong></p>",
      "newline between two bolds"
    );
    assert.cooked(
      "** hello**",
      "<p>** hello**</p>",
      "does not bold on a space boundary"
    );
    assert.cooked(
      "**hello **",
      "<p>**hello **</p>",
      "does not bold on a space boundary"
    );
    assert.cooked(
      "**你hello**",
      "<p><strong>你hello</strong></p>",
      "allows bolded chinese"
    );
  });

  test("Escaping", function (assert) {
    assert.cooked(
      "*\\*laughs\\**",
      "<p><em>*laughs*</em></p>",
      "allows escaping strong"
    );
    assert.cooked(
      "*\\_laughs\\_*",
      "<p><em>_laughs_</em></p>",
      "allows escaping em"
    );
  });

  test("New Lines", function (assert) {
    // historically we would not continue inline em or b across lines,
    // however commonmark gives us no switch to do so and we would be very non compliant.
    // turning softbreaks into a newline is just a renderer option, not a parser switch.
    assert.cooked(
      "_abc\ndef_",
      "<p><em>abc<br>\ndef</em></p>",
      "does allow inlines to span new lines"
    );
    assert.cooked(
      "_abc\n\ndef_",
      "<p>_abc</p>\n<p>def_</p>",
      "does not allow inlines to span new paragraphs"
    );
  });

  test("Oneboxing", function (assert) {
    function matches(input, regexp) {
      return !!build().cook(input).match(regexp);
    }

    assert.false(
      matches(
        "- http://www.textfiles.com/bbs/MINDVOX/FORUMS/ethics\n\n- http://drupal.org",
        /class="onebox"/
      ),
      "doesn't onebox a link within a list"
    );

    assert.true(
      matches("http://test.com", /class="onebox"/),
      "adds a onebox class to a link on its own line"
    );
    assert.true(
      matches("http://test.com\nhttp://test2.com", /onebox[\s\S]+onebox/m),
      "supports multiple links"
    );
    assert.false(
      matches("http://test.com bob", /onebox/),
      "doesn't onebox links that have trailing text"
    );

    assert.false(
      matches("[Tom Cruise](http://www.tomcruise.com/)", "onebox"),
      "Markdown links with labels are not oneboxed"
    );
    assert.false(
      matches(
        "[http://www.tomcruise.com/](http://www.tomcruise.com/)",
        "onebox"
      ),
      "Markdown links where the label is the same as the url but link is explicit"
    );

    assert.cooked(
      "http://en.wikipedia.org/wiki/Homicide:_Life_on_the_Street",
      '<p><a href="http://en.wikipedia.org/wiki/Homicide:_Life_on_the_Street" class="onebox"' +
        ' target="_blank">http://en.wikipedia.org/wiki/Homicide:_Life_on_the_Street</a></p>',
      "works with links that have underscores in them"
    );
  });

  test("links with full urls", function (assert) {
    assert.cooked(
      "[http://eviltrout.com][1] is a url\n\n[1]: http://eviltrout.com",
      '<p><a href="http://eviltrout.com">http://eviltrout.com</a> is a url</p>',
      "supports links that are full URLs"
    );
  });

  test("Code Blocks", function (assert) {
    assert.cooked(
      "<pre>\nhello\n</pre>\n",
      "<pre>\nhello\n</pre>",
      "pre blocks don't include extra lines"
    );

    assert.cooked(
      "```\na\nb\nc\n\nd\n```",
      '<pre><code class="lang-auto">a\nb\nc\n\nd\n</code></pre>',
      "treats new lines properly"
    );

    assert.cooked(
      "```\ntest\n```",
      '<pre><code class="lang-auto">test\n</code></pre>',
      "supports basic code blocks"
    );

    assert.cooked(
      "```json\n{hello: 'world'}\n```\ntrailing",
      '<pre data-code-wrap="json"><code class="lang-json">{hello: \'world\'}\n</code></pre>\n<p>trailing</p>',
      "does not truncate text after a code block"
    );

    assert.cooked(
      "```json\nline 1\n\nline 2\n\n\nline3\n```",
      '<pre data-code-wrap="json"><code class="lang-json">line 1\n\nline 2\n\n\nline3\n</code></pre>',
      "maintains new lines inside a code block"
    );

    assert.cooked(
      "hello\nworld\n```json\nline 1\n\nline 2\n\n\nline3\n```",
      '<p>hello<br>\nworld</p>\n<pre data-code-wrap="json"><code class="lang-json">line 1\n\nline 2\n\n\nline3\n</code></pre>',
      "maintains new lines inside a code block with leading content"
    );

    assert.cooked(
      "```ruby\n<header>hello</header>\n```",
      '<pre data-code-wrap="ruby"><code class="lang-ruby">&lt;header&gt;hello&lt;/header&gt;\n</code></pre>',
      "escapes code in the code block"
    );

    assert.cooked(
      `<code class="lang-js&#32;lazy-video-container">not a video</code>`,
      "<p><code>not a video</code></p>",
      "does not allow a character reference to smuggle extra code classes"
    );

    assert.cooked(
      "```text\ntext\n```",
      '<pre><code class="lang-plaintext">text\n</code></pre>',
      "handles text by adding plaintext"
    );

    assert.cooked(
      "```ruby\n# cool\n```",
      '<pre data-code-wrap="ruby"><code class="lang-ruby"># cool\n</code></pre>',
      "supports changing the language"
    );

    assert.cooked(
      "    ```\n    hello\n    ```",
      "<pre><code>```\nhello\n```\n</code></pre>",
      "only detect ``` at the beginning of lines"
    );

    assert.cooked(
      "```ruby\ndef self.parse(text)\n\n  text\nend\n```",
      '<pre data-code-wrap="ruby"><code class="lang-ruby">def self.parse(text)\n\n  text\nend\n</code></pre>',
      "allows leading spaces on lines in a code block"
    );

    assert.cooked(
      "```ruby\nhello `eviltrout`\n```",
      '<pre data-code-wrap="ruby"><code class="lang-ruby">hello `eviltrout`\n</code></pre>',
      "allows code with backticks in it"
    );

    assert.cooked(
      "```eviltrout\nhello\n```",
      '<pre data-code-wrap="eviltrout"><code class="lang-eviltrout">hello\n</code></pre>',
      "converts to custom block unknown code names"
    );

    assert.cooked(
      '```\n[quote="sam, post:1, topic:9441, full:true"]This is `<not>` a bug.[/quote]\n```',
      '<pre><code class="lang-auto">[quote=&quot;sam, post:1, topic:9441, full:true&quot;]This is `&lt;not&gt;` a bug.[/quote]\n</code></pre>',
      "allows code with backticks in it"
    );

    assert.cooked(
      "    hello\n<blockquote>test</blockquote>",
      "<pre><code>hello\n</code></pre>\n<blockquote>test</blockquote>",
      "allows an indented code block to by followed by a `<blockquote>`"
    );

    assert.cooked(
      "``` foo bar ```",
      "<p><code>foo bar</code></p>",
      "tolerates misuse of code block tags as inline code"
    );

    assert.cooked(
      "```\nline1\n```\n```\nline2\n\nline3\n```",
      '<pre><code class="lang-auto">line1\n</code></pre>\n<pre><code class="lang-auto">line2\n\nline3\n</code></pre>',
      "does not consume next block's trailing newlines"
    );

    assert.cooked(
      "    <pre>test</pre>",
      "<pre><code>&lt;pre&gt;test&lt;/pre&gt;\n</code></pre>",
      "does not parse other block types in markdown code blocks"
    );

    assert.cooked(
      "    [quote]test[/quote]",
      "<pre><code>[quote]test[/quote]\n</code></pre>",
      "does not parse other block types in markdown code blocks"
    );

    assert.cooked(
      "## a\nb\n```\nc\n```",
      '<h2><a name="a-1" class="anchor" href="#a-1" aria-label="Heading link"></a>a</h2>\n<p>b</p>\n<pre><code class="lang-auto">c\n</code></pre>',
      "handles headings with code blocks after them"
    );
  });

  test("URLs in BBCode tags", function (assert) {
    assert.cooked(
      "[img]http://eviltrout.com/eviltrout.png[/img][img]http://samsaffron.com/samsaffron.png[/img]",
      '<p><img src="http://eviltrout.com/eviltrout.png" alt role="presentation"/><img src="http://samsaffron.com/samsaffron.png" alt role="presentation"/></p>',
      "images are properly parsed"
    );

    assert.cooked(
      "[url]http://discourse.org[/url]",
      '<p><a href="http://discourse.org" data-bbcode="true">http://discourse.org</a></p>',
      "links are properly parsed"
    );

    assert.cooked(
      "[url=http://discourse.org]discourse[/url]",
      '<p><a href="http://discourse.org" data-bbcode="true">discourse</a></p>',
      "named links are properly parsed"
    );

    assert.cooked(
      "[url]https://discourse.org/path[/url]",
      '<p><a href="https://discourse.org/path" data-bbcode="true">https://discourse.org/path</a></p>',
      "paths are correctly handled"
    );

    assert.cooked(
      "[url]discourse.org/path[/url]",
      '<p><a href="https://discourse.org/path" data-bbcode="true">discourse.org/path</a></p>',
      "paths are correctly handled"
    );

    assert.cooked(
      "[url][b]discourse.org/path[/b][/url]",
      '<p><a href="https://discourse.org/path" data-bbcode="true"><span class="bbcode-b">discourse.org/path</span></a></p>',
      "paths are correctly handled"
    );

    assert.cooked(
      `[url='http://example.com/path?a=1']single quoted[/url]`,
      '<p><a href="http://example.com/path?a=1" data-bbcode="true">single quoted</a></p>',
      "single-quoted attributes are parsed correctly"
    );

    assert.cooked(
      `[url='http://example.com/"test"']url with double quotes[/url]`,
      '<p><a href="http://example.com/&quot;test&quot;" data-bbcode="true">url with double quotes</a></p>',
      "single-quoted attributes can contain double quotes"
    );

    QUOTATION_MARKS.forEach((pair, index) => {
      const [open, close] = pair;

      // Test that each delimiter can wrap a URL
      assert.cooked(
        `[url=${open}http://example.com/test${close}]test[/url]`,
        `<p><a href="http://example.com/test" data-bbcode="true">test</a></p>`,
        `delimiter ${index} (${open}${close}) parses correctly`
      );
    });
  });

  test("images", function (assert) {
    assert.cooked(
      "[![folksy logo](http://folksy.com/images/folksy-colour.png)](http://folksy.com/)",
      '<p><a href="http://folksy.com/"><img src="http://folksy.com/images/folksy-colour.png" alt="folksy logo"/></a></p>',
      "allows images with links around them"
    );

    assert.cooked(
      '<img src="data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAUAAAAFCAYAAACNbyblAAAAHElEQVQI12P4//8/w38GIAXDIBKE0DHxgljNBAAO9TXL0Y4OHwAAAABJRU5ErkJggg==" alt="Red dot">',
      '<p><img src="data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAUAAAAFCAYAAACNbyblAAAAHElEQVQI12P4//8/w38GIAXDIBKE0DHxgljNBAAO9TXL0Y4OHwAAAABJRU5ErkJggg==" alt="Red dot"></p>',
      "allows data images"
    );

    assert.cooked(
      "![](http://folksy.com/images/folksy-colour.png)",
      '<p><img src="http://folksy.com/images/folksy-colour.png" alt role="presentation"></p>'
    );
  });

  test("attachment", function (assert) {
    assert.cooked(
      "[test.pdf|attachment](upload://o8iobpLcW3WSFvVH7YQmyGlKmGM.pdf)",
      `<p><a class="attachment" href="/404" data-orig-href="upload://o8iobpLcW3WSFvVH7YQmyGlKmGM.pdf">test.pdf</a></p>`,
      "returns the correct attachment link HTML"
    );
  });

  test("attachment - mapped url - secure uploads disabled", function (assert) {
    function lookupUploadUrls() {
      let cache = {};
      cache["upload://o8iobpLcW3WSFvVH7YQmyGlKmGM.pdf"] = {
        short_url: "upload://o8iobpLcW3WSFvVH7YQmyGlKmGM.pdf",
        url: "/secure-uploads/original/3X/c/b/o8iobpLcW3WSFvVH7YQmyGlKmGM.pdf",
        short_path: "/uploads/short-url/blah",
      };
      return cache;
    }
    assert.cookedOptions(
      "[test.pdf|attachment](upload://o8iobpLcW3WSFvVH7YQmyGlKmGM.pdf)",
      {
        siteSettings: { secure_uploads: false },
        lookupUploadUrls,
      },
      `<p><a class="attachment" href="/uploads/short-url/blah">test.pdf</a></p>`,
      "returns the correct attachment link HTML when the URL is mapped without secure uploads"
    );
  });

  test("attachment - mapped url - secure uploads enabled", function (assert) {
    function lookupUploadUrls() {
      let cache = {};
      cache["upload://o8iobpLcW3WSFvVH7YQmyGlKmGM.pdf"] = {
        short_url: "upload://o8iobpLcW3WSFvVH7YQmyGlKmGM.pdf",
        url: "/secure-uploads/original/3X/c/b/o8iobpLcW3WSFvVH7YQmyGlKmGM.pdf",
        short_path: "/uploads/short-url/blah",
      };
      return cache;
    }
    assert.cookedOptions(
      "[test.pdf|attachment](upload://o8iobpLcW3WSFvVH7YQmyGlKmGM.pdf)",
      {
        siteSettings: { secure_uploads: true },
        lookupUploadUrls,
      },
      `<p><a class="attachment" href="/secure-uploads/original/3X/c/b/o8iobpLcW3WSFvVH7YQmyGlKmGM.pdf">test.pdf</a></p>`,
      "returns the correct attachment link HTML when the URL is mapped with secure uploads"
    );
  });

  test("video", function (assert) {
    assert.cooked(
      "![baby shark|video](upload://eyPnj7UzkU0AkGkx2dx8G4YM1Jx.mp4)",
      `<p><div class="video-placeholder-container" data-video-src="/404" data-orig-src="upload://eyPnj7UzkU0AkGkx2dx8G4YM1Jx.mp4">
  </div></p>`,
      "returns the correct video player HTML"
    );
  });

  test("video - mapped url - secure uploads enabled", function (assert) {
    function lookupUploadUrls() {
      let cache = {};
      cache["upload://eyPnj7UzkU0AkGkx2dx8G4YM1Jx.mp4"] = {
        short_url: "upload://eyPnj7UzkU0AkGkx2dx8G4YM1Jx.mp4",
        url: "/secure-uploads/original/3X/c/b/test.mp4",
        short_path: "/uploads/short-url/blah",
      };
      return cache;
    }
    assert.cookedOptions(
      "![baby shark|video](upload://eyPnj7UzkU0AkGkx2dx8G4YM1Jx.mp4)",
      {
        siteSettings: { secure_uploads: true },
        lookupUploadUrls,
      },
      `<p><div class="video-placeholder-container" data-video-src="/secure-uploads/original/3X/c/b/test.mp4">
  </div></p>`,
      "returns the correct video HTML when the URL is mapped with secure uploads, removing data-orig-src"
    );
  });

  test("audio", function (assert) {
    assert.cooked(
      "![young americans|audio](upload://eyPnj7UzkU0AkGkx2dx8G4YM1Jx.mp3)",
      `<p><audio preload="metadata" controls>
    <source src="/404" data-orig-src="upload://eyPnj7UzkU0AkGkx2dx8G4YM1Jx.mp3">
    <a href="/404">/404</a>
  </audio></p>`,
      "returns the correct audio player HTML"
    );
  });

  test("audio - mapped url - secure uploads enabled", function (assert) {
    function lookupUploadUrls() {
      let cache = {};
      cache["upload://eyPnj7UzkU0AkGkx2dx8G4YM1Jx.mp3"] = {
        short_url: "upload://eyPnj7UzkU0AkGkx2dx8G4YM1Jx.mp3",
        url: "/secure-uploads/original/3X/c/b/test.mp3",
        short_path: "/uploads/short-url/blah",
      };
      return cache;
    }
    assert.cookedOptions(
      "![baby shark|audio](upload://eyPnj7UzkU0AkGkx2dx8G4YM1Jx.mp3)",
      {
        siteSettings: { secure_uploads: true },
        lookupUploadUrls,
      },
      `<p><audio preload="metadata" controls>
    <source src="/secure-uploads/original/3X/c/b/test.mp3">
    <a href="/secure-uploads/original/3X/c/b/test.mp3">/secure-uploads/original/3X/c/b/test.mp3</a>
  </audio></p>`,
      "returns the correct audio HTML when the URL is mapped with secure uploads, removing data-orig-src"
    );
  });

  test("media attributes are escaped without the sanitizer", function (assert) {
    const md = build();
    md.disableSanitizer();

    for (const type of ["video", "audio"]) {
      const html = md.cook(`![clip|${type}](/clip (upload://a"b))`);
      assert.true(html.includes('data-orig-src="upload://a&quot;b"'), type);
    }

    const preview = build({ ...rawOpts, previewing: true });
    preview.disableSanitizer();
    const html = preview.cook('![clip|video](/clip (upload://a"b))');
    assert.true(html.includes('data-orig-src-id="a&quot;b"'));
  });

  test("censoring", function (assert) {
    assert.cookedOptions(
      "Pleased to meet you, but pleeeease call me later, xyz123",
      {
        censoredRegexp: [{ "(xyz*|plee+ase)": { case_sensitive: false } }],
      },
      "<p>Pleased to meet you, but ■■■■■■■■■ call me later, ■■■123</p>",
      "supports censoring"
    );
    // More tests in pretty_text_spec.rb
  });

  test("code blocks/spans hoisting", function (assert) {
    assert.cooked(
      "```\n\n    some code\n```",
      '<pre><code class="lang-auto">\n    some code\n</code></pre>',
      "works when nesting standard markdown code blocks within a fenced code block"
    );

    assert.cooked(
      "`$&`",
      "<p><code>$&amp;</code></p>",
      "works even when hoisting special replacement patterns"
    );
  });

  test("hoisted raw HTML is not restored inside an attribute value", function (assert) {
    const onebox = document.createElement("aside");
    onebox.className = "onebox";
    onebox.title = "injected=1 y=";
    setLocalCache("http://test.com", onebox);

    try {
      assert.true(
        build().cook("http://test.com").includes('title="injected=1 y="'),
        "restores a cached onebox that stands where text may stand"
      );

      assert.false(
        build()
          .cook("<div data-x='\n\nhttp://test.com\n\n</div '>hello</div>")
          .includes("injected=1"),
        "leaves the cached onebox out of the attribute value the post placed it in"
      );
    } finally {
      resetLocalCache();
    }
  });

  test("hoisted raw HTML is not restored inside a tag during nested substitution", function (assert) {
    // A hoisted value may itself hold another key, which is how a nested block
    // is restored. Where that inner key lands is decided by the outer value, so
    // it has to be re-checked between substitutions rather than once up front.
    const outer = "1b4e28ba-2fa1-4d9b-b3f8-2e1dd3f7a0c1";
    const inner = "9f2c17e5-8b3d-4a62-91c4-6d0ab5e7f3d2";

    assert.strictEqual(
      unhoistForCooked(
        {
          [outer]: `<div class="wrap">${inner}</div>`,
          [inner]: "<p>nested</p>",
        },
        outer
      ),
      '<div class="wrap"><p>nested</p></div>',
      "restores a nested key that stands where text may stand"
    );

    assert.strictEqual(
      unhoistForCooked(
        { [outer]: `<div data-x="${inner}">`, [inner]: '" id="pwn" y="' },
        outer
      ),
      '<div data-x="">',
      "drops a nested key that the outer value put inside a tag"
    );
  });

  test("basic bbcode", function (assert) {
    assert.cookedPara(
      "[b]strong[/b]",
      '<span class="bbcode-b">strong</span>',
      "bolds text"
    );
    assert.cookedPara(
      "[i]emphasis[/i]",
      '<span class="bbcode-i">emphasis</span>',
      "italics text"
    );
    assert.cookedPara(
      "[u]underlined[/u]",
      '<span class="bbcode-u">underlined</span>',
      "underlines text"
    );
    assert.cookedPara(
      "[s]strikethrough[/s]",
      '<span class="bbcode-s">strikethrough</span>',
      "strikes-through text"
    );
    assert.cookedPara(
      "[img]http://eviltrout.com/eviltrout.png[/img]",
      '<img src="http://eviltrout.com/eviltrout.png" alt role="presentation">',
      "links images"
    );
    assert.cookedPara(
      "[email]eviltrout@mailinator.com[/email]",
      '<a href="mailto:eviltrout@mailinator.com" data-bbcode="true">eviltrout@mailinator.com</a>',
      "supports [email] without a title"
    );
    assert.cookedPara(
      "[b]evil [i]trout[/i][/b]",
      '<span class="bbcode-b">evil <span class="bbcode-i">trout</span></span>',
      "allows embedding of tags"
    );
    assert.cookedPara(
      "[EMAIL]eviltrout@mailinator.com[/EMAIL]",
      '<a href="mailto:eviltrout@mailinator.com" data-bbcode="true">eviltrout@mailinator.com</a>',
      "supports upper case bbcode"
    );
    assert.cookedPara(
      "[b]strong [b]stronger[/b][/b]",
      '<span class="bbcode-b">strong <span class="bbcode-b">stronger</span></span>',
      "accepts nested bbcode tags"
    );
  });

  test("urls", function (assert) {
    assert.cookedPara(
      "[url]not a url[/url]",
      "not a url",
      "supports [url] that isn't a url"
    );
    assert.cookedPara(
      "[url]abc.com[/url]",
      '<a href="https://abc.com" data-bbcode="true">abc.com</a>',
      "magically links using linkify"
    );
    assert.cookedPara(
      "[url]http://bettercallsaul.com[/url]",
      '<a href="http://bettercallsaul.com" data-bbcode="true">http://bettercallsaul.com</a>',
      "supports [url] without parameter"
    );
    assert.cookedPara(
      "[url=http://example.com]example[/url]",
      '<a href="http://example.com" data-bbcode="true">example</a>',
      "supports [url] with given href"
    );
    assert.cookedPara(
      "[url=http://www.example.com][img]http://example.com/logo.png[/img][/url]",
      '<a href="http://www.example.com" data-bbcode="true"><img src="http://example.com/logo.png" alt role="presentation"></a>',
      "supports [url] with an embedded [img]"
    );
  });
  test("invalid bbcode", function (assert) {
    assert.cooked(
      "[code]I am not closed\n\nThis text exists.",
      "<p>[code]I am not closed</p>\n<p>This text exists.</p>",
      "does not raise an error with an open bbcode tag"
    );
  });

  test("code", function (assert) {
    assert.cooked(
      "[code]\nx++\n[/code]",
      '<pre><code class="lang-auto">x++</code></pre>',
      "makes code into pre"
    );
    assert.cooked(
      "[code]\nx++\ny++\nz++\n[/code]",
      '<pre><code class="lang-auto">x++\ny++\nz++</code></pre>',
      "makes code into pre"
    );
    assert.cooked(
      "[code]\nabc\n#def\n[/code]",
      '<pre><code class="lang-auto">abc\n#def</code></pre>',
      "handles headings in a [code] block"
    );
    assert.cooked(
      "[code]\n   s\n[/code]",
      '<pre><code class="lang-auto">   s</code></pre>',
      "doesn't trim leading whitespace"
    );
    assert.cooked(
      "> [code]\n> line 1\n> line 2\n> line 3\n> [/code]",
      '<blockquote>\n<pre><code class="lang-auto">line 1\nline 2\nline 3</code></pre>\n</blockquote>',
      "supports quoting a whole [code] block"
    );
  });

  test("tags with arguments", function (assert) {
    assert.cookedPara(
      "[url=http://bettercallsaul.com]better call![/url]",
      '<a href="http://bettercallsaul.com" data-bbcode="true">better call!</a>',
      "supports [url] with a title"
    );
    assert.cookedPara(
      "[email=eviltrout@mailinator.com]evil trout[/email]",
      '<a href="mailto:eviltrout@mailinator.com" data-bbcode="true">evil trout</a>',
      "supports [email] with a title"
    );
    assert.cookedPara(
      "[u][i]abc[/i][/u]",
      '<span class="bbcode-u"><span class="bbcode-i">abc</span></span>',
      "can nest tags"
    );
    assert.cookedPara(
      "[b]first[/b] [b]second[/b]",
      '<span class="bbcode-b">first</span> <span class="bbcode-b">second</span>',
      "can bold two things on the same line"
    );
  });

  test("quote formatting", function (assert) {
    assert.cooked(
      '[quote="EvilTrout, post:123, topic:456, full:true"]\n[sam]\n[/quote]',
      `<aside class=\"quote no-group\" data-username=\"EvilTrout\" data-post=\"123\" data-topic=\"456\" data-full=\"true\">
<div class=\"title\">
<div class=\"quote-controls\"></div>
 EvilTrout:</div>
<blockquote>
<p>[sam]</p>
</blockquote>
</aside>`,
      "allows quotes with [] inside"
    );

    assert.cooked(
      '[quote="eviltrout, post:1, topic:1"]\nabc\n[/quote]',
      `<aside class=\"quote no-group\" data-username=\"eviltrout\" data-post=\"1\" data-topic=\"1\">
<div class=\"title\">
<div class=\"quote-controls\"></div>
 eviltrout:</div>
<blockquote>
<p>abc</p>
</blockquote>
</aside>`,
      "renders quotes properly"
    );

    assert.cooked(
      '[quote="eviltrout, post:1, topic:1"]\nabc\n[/quote]\nhello',
      `<aside class=\"quote no-group\" data-username=\"eviltrout\" data-post=\"1\" data-topic=\"1\">
<div class=\"title\">
<div class=\"quote-controls\"></div>
 eviltrout:</div>
<blockquote>
<p>abc</p>
</blockquote>
</aside>
<p>hello</p>`,
      "handles new lines properly"
    );

    assert.cooked(
      '[quote="Alice, post:1, topic:1"]\n[quote="Bob, post:2, topic:1"]\n[/quote]\n[/quote]',
      `<aside class=\"quote no-group\" data-username=\"Alice\" data-post=\"1\" data-topic=\"1\">
<div class=\"title\">
<div class=\"quote-controls\"></div>
 Alice:</div>
<blockquote>
<aside class=\"quote no-group\" data-username=\"Bob\" data-post=\"2\" data-topic=\"1\">
<div class=\"title\">
<div class=\"quote-controls\"></div>
 Bob:</div>
<blockquote></blockquote>
</aside>
</blockquote>
</aside>`,
      "quotes can be nested"
    );

    assert.cooked(
      '[quote="Alice, post:1, topic:1"]\n[quote="Bob, post:2, topic:1"]\n[/quote]',
      `<p>[quote=&quot;Alice, post:1, topic:1&quot;]</p>
<aside class=\"quote no-group\" data-username=\"Bob\" data-post=\"2\" data-topic=\"1\">
<div class=\"title\">
<div class=\"quote-controls\"></div>
 Bob:</div>
<blockquote></blockquote>
</aside>`,
      "handles mismatched nested quote tags (non greedy)"
    );

    assert.cooked(
      "[quote=\"Alice, post:1, topic:1\"]\n```javascript\nvar foo ='foo';\nvar bar = 'bar';\n```\n[/quote]",
      `<aside class=\"quote no-group\" data-username=\"Alice\" data-post=\"1\" data-topic=\"1\">
<div class=\"title\">
<div class=\"quote-controls\"></div>
 Alice:</div>
<blockquote>
<pre data-code-wrap=\"javascript\"><code class=\"lang-javascript\">var foo ='foo';
var bar = 'bar';
</code></pre>
</blockquote>
</aside>`,
      "quotes can have code blocks without leading newline"
    );

    assert.cooked(
      "[quote=\"Alice, post:1, topic:1\"]\n\n```javascript\nvar foo ='foo';\nvar bar = 'bar';\n```\n[/quote]",
      `<aside class=\"quote no-group\" data-username=\"Alice\" data-post=\"1\" data-topic=\"1\">
<div class=\"title\">
<div class=\"quote-controls\"></div>
 Alice:</div>
<blockquote>
<pre data-code-wrap=\"javascript\"><code class=\"lang-javascript\">var foo ='foo';
var bar = 'bar';
</code></pre>
</blockquote>
</aside>`,
      "quotes can have code blocks with leading newline"
    );
  });

  test("quotes with trailing formatting", function (assert) {
    const result = build().cook(
      '[quote="EvilTrout, post:123, topic:456, full:true"]\nhello\n[/quote]\n*Test*'
    );
    assert.strictEqual(
      result,
      `<aside class=\"quote no-group\" data-username=\"EvilTrout\" data-post=\"123\" data-topic=\"456\" data-full=\"true\">
<div class=\"title\">
<div class=\"quote-controls\"></div>
 EvilTrout:</div>
<blockquote>
<p>hello</p>
</blockquote>
</aside>
<p><em>Test</em></p>`,
      "allows trailing formatting"
    );
  });

  test("enable/disable features", function (assert) {
    assert.cookedOptions("|a|\n--\n|a|", { features: { table: false } }, "");
    assert.cooked(
      "|a|\n--\n|a|",
      `<div class="md-table">
<table>
<thead>
<tr>
<th>a</th>
</tr>
</thead>
<tbody>
<tr>
<td>a</td>
</tr>
</tbody>
</table>
</div>`
    );
  });

  test("customizing markdown-it rules", function (assert) {
    assert.cookedOptions(
      "**bold**",
      { markdownItRules: [] },
      "<p>**bold**</p>",
      "does not apply bold markdown when rule is not enabled"
    );

    assert.cookedOptions(
      "**bold**",
      { markdownItRules: ["emphasis"] },
      "<p><strong>bold</strong></p>",
      "applies bold markdown when rule is enabled"
    );
  });

  test("features override", function (assert) {
    assert.cookedOptions(
      ":grin: @sam",
      { featuresOverride: [] },
      "<p>:grin: @sam</p>",
      "does not cook emojis when Discourse markdown engines are disabled"
    );

    assert.cookedOptions(
      ":grin: @sam",
      { featuresOverride: ["emoji"] },
      `<p><img src="/images/emoji/twitter/grin.png?v=${v}" title=":grin:" class="emoji" alt=":grin:" loading="lazy" width="20" height="20"> @sam</p>`,
      "cooks emojis when only the emoji markdown engine is enabled"
    );

    assert.cookedOptions(
      ":grin: @sam",
      { featuresOverride: ["mentions", "text-post-process"] },
      `<p>:grin: <span class="mention">@sam</span></p>`,
      "cooks mentions when only the mentions markdown engine is enabled"
    );
  });

  test("emoji", function (assert) {
    assert.cooked(
      ":smile:",
      `<p><img src="/images/emoji/twitter/smile.png?v=${v}" title=":smile:" class="emoji only-emoji" alt=":smile:" loading="lazy" width="20" height="20"></p>`
    );
    assert.cooked(
      ":(",
      `<p><img src="/images/emoji/twitter/frowning.png?v=${v}" title=":frowning:" class="emoji only-emoji" alt=":frowning:" loading="lazy" width="20" height="20"></p>`
    );
    assert.cooked(
      "8-)",
      `<p><img src="/images/emoji/twitter/sunglasses.png?v=${v}" title=":sunglasses:" class="emoji only-emoji" alt=":sunglasses:" loading="lazy" width="20" height="20"></p>`
    );
  });

  test("emoji - enable_inline_emoji_translation", function (assert) {
    assert.cookedOptions(
      "test:smile:test",
      { siteSettings: { enable_inline_emoji_translation: false } },
      `<p>test:smile:test</p>`
    );

    assert.cookedOptions(
      "test:smile:test",
      { siteSettings: { enable_inline_emoji_translation: true } },
      `<p>test<img src="/images/emoji/twitter/smile.png?v=${v}" title=":smile:" class="emoji" alt=":smile:" loading="lazy" width="20" height="20">test</p>`
    );
  });

  test("emoji - boundary check allows zero-width space before emoji", function (assert) {
    // When emojiUnicodeReplacer converts Unicode emoji after text, it inserts
    // a zero-width space (\u200b) before the :emoji: to help with word boundaries.
    // The markdown-it emoji processing must recognize this as a valid boundary.
    assert.cooked(
      "example\u200b:heart_eyes:",
      `<p>example\u200b<img src="/images/emoji/twitter/heart_eyes.png?v=${v}" title=":heart_eyes:" class="emoji" alt=":heart_eyes:" loading="lazy" width="20" height="20"></p>`,
      "zero-width space is a valid emoji boundary"
    );
  });

  test("emoji - emojiSet", function (assert) {
    assert.cookedOptions(
      ":smile:",
      { siteSettings: { emoji_set: "twitter" } },
      `<p><img src="/images/emoji/twitter/smile.png?v=${v}" title=":smile:" class="emoji only-emoji" alt=":smile:" loading="lazy" width="20" height="20"></p>`
    );
  });

  test("emoji - emojiCDN", function (assert) {
    assert.cookedOptions(
      ":smile:",
      {
        siteSettings: {
          emoji_set: "twitter",
          external_emoji_url: "https://emoji.hosting.service",
        },
      },
      `<p><img src="https://emoji.hosting.service/twitter/smile.png?v=${v}" title=":smile:" class="emoji only-emoji" alt=":smile:" loading="lazy" width="20" height="20"></p>`
    );
  });

  test("emoji - registerEmoji", function (assert) {
    registerEmoji("foo", "/images/d-logo-sketch.png");

    assert.cookedOptions(
      ":foo:",
      {},
      `<p><img src="/images/d-logo-sketch.png?v=${v}" title=":foo:" class="emoji emoji-custom only-emoji" alt=":foo:" loading="lazy" width="20" height="20"></p>`
    );

    registerEmoji("bar", "/images/avatar.png", "baz");

    assert.cookedOptions(
      ":bar:",
      {},
      `<p><img src="/images/avatar.png?v=${v}" title=":bar:" class="emoji emoji-custom only-emoji" alt=":bar:" loading="lazy" width="20" height="20"></p>`
    );
  });

  test("extractDataAttribute", function (assert) {
    assert.deepEqual(extractDataAttribute("foo="), ["data-foo", ""]);
    assert.deepEqual(extractDataAttribute("foo=bar"), ["data-foo", "bar"]);

    assert.strictEqual(extractDataAttribute("foo?=bar"), null);
    assert.strictEqual(
      extractDataAttribute("https://discourse.org/?q=hello"),
      null
    );
  });

  test("video - display placeholder when previewing", function (assert) {
    assert.cookedOptions(
      `![baby shark|video](upload://eyPnj7UzkU0AkGkx2dx8G4YM1Jx.mp4)`,
      { previewing: true },
      `<p><div class="onebox-placeholder-container" data-orig-src-id="eyPnj7UzkU0AkGkx2dx8G4YM1Jx">
        <span class="placeholder-icon video"></span>
      </div></p>`
    );
  });

  test("image controls add only identifying attributes when previewing", function (assert) {
    assert.cookedOptions(
      "![cat|690x313](upload://eyPnj7UzkU0AkGkx2dx8G4YM1Jx.png)",
      { previewing: true },
      `<p><img src="/images/transparent.png" alt="cat" data-orig-src="upload://eyPnj7UzkU0AkGkx2dx8G4YM1Jx.png" data-image-index="0" data-scale="100" data-image-run="1" width="690" height="313" class="resizable"></p>`
    );
  });

  test("button tags are stripped when previewing", function (assert) {
    assert.cookedOptions(
      `<button class="delete-image-button">delete</button>`,
      { previewing: true },
      `<p>delete</p>`
    );
  });

  test("typographer arrows", function (assert) {
    const enabledTypographer = {
      siteSettings: { enable_markdown_typographer: true },
    };

    // Replace arrows
    assert.cookedOptions(
      "--> <--",
      enabledTypographer,
      "<p> \u2192 \u2190 </p>"
    );
    assert.cookedOptions("a -> b", enabledTypographer, "<p>a \u2192 b</p>");
    assert.cookedOptions("a <- b", enabledTypographer, "<p>a \u2190 b</p>");
    assert.cookedOptions("a --> b", enabledTypographer, "<p>a \u2192 b</p>");
    assert.cookedOptions("-->", enabledTypographer, "<p> \u2192 </p>");
    assert.cookedOptions("<--", enabledTypographer, "<p> \u2190 </p>");
    assert.cookedOptions("<->", enabledTypographer, "<p> \u2194 </p>");
    assert.cookedOptions("<-->", enabledTypographer, "<p> \u2194 </p>");

    // Don't replace arrows
    assert.cookedOptions("<!-- an html comment -->", enabledTypographer, "");
    assert.cookedOptions(
      "(<--not an arrow)",
      enabledTypographer,
      "<p>(&lt;–not an arrow)</p>"
    );
    assert.cookedOptions("asd-->", enabledTypographer, "<p>asd–&gt;</p>");
    assert.cookedOptions(" asd--> ", enabledTypographer, "<p>asd–&gt;</p>");
    assert.cookedOptions(" asd-->", enabledTypographer, "<p>asd–&gt;</p>");
    assert.cookedOptions("-->asd", enabledTypographer, "<p>–&gt;asd</p>");
    assert.cookedOptions(" -->asd ", enabledTypographer, "<p>–&gt;asd</p>");
    assert.cookedOptions(" -->asd", enabledTypographer, "<p>–&gt;asd</p>");
  });

  test("default typographic replacements", function (assert) {
    const enabledTypographer = {
      siteSettings: { enable_markdown_typographer: true },
    };

    assert.cookedOptions("(bad)", enabledTypographer, "<p>(bad)</p>");
    assert.cookedOptions("+-5", enabledTypographer, "<p>±5</p>");
    assert.cookedOptions(
      "test.. test... test..... test?..... test!...",
      enabledTypographer,
      "<p>test.. test… test… test?.. test!..</p>"
    );
    assert.cookedOptions(
      "!!!!!! ???? ,,",
      enabledTypographer,
      "<p>!!! ??? ,</p>"
    );
    assert.cookedOptions(
      "!!!!!! ???? ,,",
      enabledTypographer,
      "<p>!!! ??? ,</p>"
    );
    assert.cookedOptions("(tm) (TM)", enabledTypographer, "<p>™ ™</p>");
    assert.cookedOptions("(pa) (PA)", enabledTypographer, "<p>¶ ¶</p>");
  });

  test("default typographic replacements - dashes", function (assert) {
    const enabledTypographer = {
      siteSettings: { enable_markdown_typographer: true },
    };

    assert.cookedOptions(
      "---markdownit --- super---",
      enabledTypographer,
      "<p>—markdownit — super—</p>"
    );
    assert.cookedOptions(
      "markdownit---awesome",
      enabledTypographer,
      "<p>markdownit—awesome</p>"
    );
    assert.cookedOptions("abc ----", enabledTypographer, "<p>abc ----</p>");
    assert.cookedOptions(
      "--markdownit -- super--",
      enabledTypographer,
      "<p>–markdownit – super–</p>"
    );
    assert.cookedOptions(
      "markdownit--awesome",
      enabledTypographer,
      "<p>markdownit–awesome</p>"
    );
    assert.cookedOptions("1---2---3", enabledTypographer, "<p>1—2—3</p>");
    assert.cookedOptions("1--2--3", enabledTypographer, "<p>1–2–3</p>");
    assert.cookedOptions(
      "<p>1 – – 3</p>",
      enabledTypographer,
      "<p>1 – – 3</p>"
    );
  });

  test("disabled typographic replacements", function (assert) {
    const enabledTypographer = {
      siteSettings: { enable_markdown_typographer: true },
    };

    assert.cookedOptions("(c) (C)", enabledTypographer, "<p>(c) (C)</p>");
    assert.cookedOptions("(r) (R)", enabledTypographer, "<p>(r) (R)</p>");
    assert.cookedOptions("(p) (P)", enabledTypographer, "<p>(p) (P)</p>");
  });

  test("watched words replace", function (assert) {
    const opts = {
      watchedWordsReplace: {
        "(?:\\W|^)(fun)(?=\\W|$)": {
          word: "fun",
          replacement: "times",
          case_sensitive: false,
        },
      },
    };

    assert.cookedOptions("test fun funny", opts, "<p>test times funny</p>");
    assert.cookedOptions("constructor", opts, "<p>constructor</p>");
  });

  test("watched words replace stays consistent alongside emojis", function (assert) {
    const opts = {
      watchedWordsReplace: {
        "(?:(?<![\\p{L}\\p{M}\\p{N}\\p{Pc}]))((?:(?<!\\S)\\S*|(?<=\\S)[\\p{L}\\p{M}\\p{N}\\p{Pc}]*)red cap)(?:(?![\\p{L}\\p{M}\\p{N}\\p{Pc}]))":
          {
            word: "*red cap",
            replacement: "raincap",
            case_sensitive: false,
          },
      },
    };

    assert.cookedOptions(
      "red cap/infrared cap",
      opts,
      "<p>raincap/raincap</p>"
    );
    assert.cookedOptions(
      "red cap/infrared cap :smile:",
      opts,
      `<p>raincap/raincap <img src="/images/emoji/twitter/smile.png?v=${v}" title=":smile:" class="emoji" alt=":smile:" loading="lazy" width="20" height="20"></p>`
    );

    const singlePassOpts = {
      watchedWordsReplace: {
        "(?:(?<![\\p{L}\\p{M}\\p{N}\\p{Pc}]))(discourse)(?:(?![\\p{L}\\p{M}\\p{N}\\p{Pc}]))":
          {
            word: "discourse",
            replacement: "Discourse forum",
            case_sensitive: false,
          },
        "(?:(?<![\\p{L}\\p{M}\\p{N}\\p{Pc}]))(bravo)(?:(?![\\p{L}\\p{M}\\p{N}\\p{Pc}]))":
          {
            word: "bravo",
            replacement: ":smile:",
            case_sensitive: false,
          },
      },
    };

    assert.cookedOptions(
      "DISCOURSE :smile:",
      singlePassOpts,
      `<p>Discourse forum <img src="/images/emoji/twitter/smile.png?v=${v}" title=":smile:" class="emoji" alt=":smile:" loading="lazy" width="20" height="20"></p>`
    );
    assert.cookedOptions(
      "[BRAVO](https://example.com)",
      singlePassOpts,
      '<p><a href="https://example.com">BRAVO</a></p>'
    );
    assert.cookedOptions(
      "[DISCOURSE :smile:](https://example.com)",
      singlePassOpts,
      `<p><a href="https://example.com">DISCOURSE <img src="/images/emoji/twitter/smile.png?v=${v}" title=":smile:" class="emoji" alt=":smile:" loading="lazy" width="20" height="20"></a></p>`
    );

    const blankAndEmojiOpts = {
      watchedWordsReplace: {
        "(?:(?<![\\p{L}\\p{M}\\p{N}\\p{Pc}]))(astrafiller)(?:(?![\\p{L}\\p{M}\\p{N}\\p{Pc}]))":
          {
            word: "astrafiller",
            case_sensitive: false,
          },
        "(?:(?<![\\p{L}\\p{M}\\p{N}\\p{Pc}]))(:smile:)(?:(?![\\p{L}\\p{M}\\p{N}\\p{Pc}]))":
          {
            word: ":smile:",
            replacement: ":heart:",
            case_sensitive: false,
          },
      },
    };

    assert.cookedOptions(
      "Before astrafiller after",
      blankAndEmojiOpts,
      "<p>Before  after</p>"
    );
    assert.cookedOptions(
      ":smile:",
      blankAndEmojiOpts,
      `<p><img src="/images/emoji/twitter/heart.png?v=${v}" title=":heart:" class="emoji only-emoji" alt=":heart:" loading="lazy" width="20" height="20"></p>`
    );

    const linkAndCensorOpts = {
      censoredRegexp: [
        {
          "(?:(?<![\\p{L}\\p{M}\\p{N}\\p{Pc}]))(red cat)(?:(?![\\p{L}\\p{M}\\p{N}\\p{Pc}]))":
            { case_sensitive: false },
        },
      ],
      watchedWordsLink: {
        "(?:(?<![\\p{L}\\p{M}\\p{N}\\p{Pc}]))(cat)(?:(?![\\p{L}\\p{M}\\p{N}\\p{Pc}]))":
          {
            word: "cat",
            replacement: "https://example.com",
            case_sensitive: false,
          },
        "(?:(?<![\\p{L}\\p{M}\\p{N}\\p{Pc}]))(smile)(?:(?![\\p{L}\\p{M}\\p{N}\\p{Pc}]))":
          {
            word: "smile",
            replacement: "https://example.com",
            case_sensitive: false,
          },
      },
    };

    assert.cookedOptions("red cat", linkAndCensorOpts, "<p>■■■■■■■</p>");
    assert.cookedOptions(
      "smile :smile:",
      linkAndCensorOpts,
      `<p><a href="https://example.com">smile</a> <img src="/images/emoji/twitter/smile.png?v=${v}" title=":smile:" class="emoji" alt=":smile:" loading="lazy" width="20" height="20"></p>`
    );
  });

  test("watched words replace every match in a token-dense paragraph", function (assert) {
    const opts = {
      watchedWordsReplace: {
        "(?:\\W|^)(fun)(?=\\W|$)": {
          word: "fun",
          replacement: "times",
          case_sensitive: false,
        },
      },
    };

    const segments = Array.from({ length: 100 }, () => "**fun**");
    const expected = Array.from(
      { length: 100 },
      () => "<strong>times</strong>"
    );

    assert.cookedOptions(
      segments.join(" "),
      opts,
      `<p>${expected.join(" ")}</p>`
    );
  });

  test("quote headers use the display name captured by the last username attribute", function (assert) {
    assert.cooked(
      '[quote="A, post:2, username:x, post:3, username:y"]\nhello\n[/quote]',
      '<aside class="quote no-group" data-username="y" data-display-name="A, post:2, username:x" data-post="3">\n<div class="title">\n<div class="quote-controls"></div>\n A, post:2, username:x:</div>\n<blockquote>\n<p>hello</p>\n</blockquote>\n</aside>'
    );

    assert.cooked(
      '[quote="A, post:2, username:x, post:3"]\nhello\n[/quote]',
      '<aside class="quote no-group" data-username="x" data-display-name="A" data-post="3">\n<div class="title">\n<div class="quote-controls"></div>\n A:</div>\n<blockquote>\n<p>hello</p>\n</blockquote>\n</aside>'
    );
  });

  test("watched words link", function (assert) {
    const opts = {
      watchedWordsLink: {
        "(?:\\W|^)(fun)(?=\\W|$)": {
          word: "fun",
          replacement: "https://discourse.org",
          case_sensitive: false,
        },
      },
    };

    assert.cookedOptions(
      "test fun funny",
      opts,
      '<p>test <a href="https://discourse.org">fun</a> funny</p>'
    );
  });

  test("watched words replace and link adjacent to emojis", function (assert) {
    const adjacentOpts = {
      siteSettings: { enable_emoji_shortcuts: true },
      watchedWordsReplace: {
        "(?:\\W|^)(:wave:)(?=\\W|$)": {
          regexp: ":wave:",
          replacement: "waving",
          case_sensitive: true,
        },
        "(?:\\W|^)(bye :\\()(?=\\W|$)": {
          regexp: "bye :\\(",
          replacement: "goodbye",
          case_sensitive: false,
        },
      },
      watchedWordsLink: {
        "(?:\\W|^)(film\\S*)(?=\\W|$)": {
          regexp: "film\\S*",
          replacement: "https://example.com/films",
          case_sensitive: false,
        },
      },
    };

    assert.cookedOptions(
      ":WAVE:",
      adjacentOpts,
      `<p><img src="/images/emoji/twitter/wave.png?v=${v}" title=":wave:" class="emoji only-emoji" alt=":wave:" loading="lazy" width="20" height="20"></p>`
    );

    assert.cookedOptions("bye :(", adjacentOpts, "<p>goodbye</p>");

    assert.cookedOptions(
      "films!:heart:",
      adjacentOpts,
      `<p><a href="https://example.com/films">films!</a><img src="/images/emoji/twitter/heart.png?v=${v}" title=":heart:" class="emoji" alt=":heart:" loading="lazy" width="20" height="20"></p>`
    );
  });

  test("watched words per-segment link budget and overlapping emoji phrases", function (assert) {
    const perSegmentBudgetOpts = {
      watchedWordsReplace: {
        "(?:\\W|^)(colour)(?=\\W|$)": {
          regexp: "colour",
          replacement: "color",
          case_sensitive: false,
        },
        "(?:\\W|^)(finale)(?=\\W|$)": {
          regexp: "finale",
          replacement: "end",
          case_sensitive: false,
        },
      },
      watchedWordsLink: {
        "(?:\\W|^)(book)(?=\\W|$)": {
          regexp: "book",
          replacement: "https://example.com/books",
          case_sensitive: false,
        },
      },
    };

    const perSegmentEngine = build(
      deepMerge({}, rawOpts, perSegmentBudgetOpts)
    );
    const manyBooks = perSegmentEngine.cook(
      `${Array(60).fill("book").join(" ")} :heart: ${Array(60).fill("book").join(" ")}`
    );
    assert.strictEqual(
      manyBooks.match(/href="https:\/\/example\.com\/books"/g)?.length,
      120
    );

    const denseFollow = perSegmentEngine.cook(
      `book finale :heart: ${Array(100).fill("colour").join(" ")}`
    );
    assert.true(
      denseFollow.startsWith(
        '<p><a href="https://example.com/books">book</a> end <img '
      )
    );

    const overlappingEmojiEngine = build(
      deepMerge({}, rawOpts, {
        watchedWordsReplace: {
          "(?:\\W|^)(I love :heart:)(?=\\W|$)": {
            regexp: "I love :heart:",
            replacement: ":star:",
            case_sensitive: false,
          },
          "(?:\\W|^)(love :heart:)(?=\\W|$)": {
            regexp: "love :heart:",
            replacement: ":smile:",
            case_sensitive: false,
          },
          "(?:\\W|^)(:heart:)(?=\\W|$)": {
            regexp: ":heart:",
            replacement: ":sunny:",
            case_sensitive: false,
          },
          "(?:\\W|^)(:wave:)(?=\\W|$)": {
            regexp: ":wave:",
            replacement: "hello",
            case_sensitive: false,
          },
        },
      })
    );

    const phrases = Array(51).fill("I love :heart:").join(" ");
    const leadingWave = overlappingEmojiEngine.cook(`:wave: ${phrases}`);
    assert.true(leadingWave.startsWith("<p>hello <img "));
    assert.strictEqual(leadingWave.match(/title=":star:"/g)?.length, 51);

    const trailingWave = overlappingEmojiEngine.cook(`${phrases} :wave:`);
    assert.true(trailingWave.endsWith(" hello</p>"));
    assert.strictEqual(trailingWave.match(/title=":star:"/g)?.length, 51);

    const rewindOverlapEngine = build(
      deepMerge({}, rawOpts, {
        watchedWordsReplace: {
          "(?:\\W|^)(great :heart:)(?=\\W|$)": {
            regexp: "great :heart:",
            replacement: ":star:",
            case_sensitive: false,
          },
          "(?:\\W|^)(:heart: :heart:)(?=\\W|$)": {
            regexp: ":heart: :heart:",
            replacement: ":sunny:",
            case_sensitive: false,
          },
          "(?:\\W|^)(great :smile: now)(?=\\W|$)": {
            regexp: "great :smile: now",
            replacement: ":star:",
            case_sensitive: false,
          },
          "(?:\\W|^)(now now)(?=\\W|$)": {
            regexp: "now now",
            replacement: ":sunny:",
            case_sensitive: false,
          },
          "(?:\\W|^)(okay soon)(?=\\W|$)": {
            regexp: "okay soon",
            replacement: "good",
            case_sensitive: false,
          },
          "(?:\\W|^)(soon :wave: soon)(?=\\W|$)": {
            regexp: "soon :wave: soon",
            replacement: ":sunny:",
            case_sensitive: false,
          },
        },
      })
    );

    const emojiPair = rewindOverlapEngine.cook("great :heart: :heart: :heart:");
    assert.strictEqual(emojiPair.match(/title=":star:"/g)?.length, 1);
    assert.strictEqual(emojiPair.match(/title=":sunny:"/g)?.length, 1);
    assert.false(emojiPair.includes('title=":heart:"'));

    const emojiThenTextPair = rewindOverlapEngine.cook(
      "great :smile: now now now"
    );
    assert.strictEqual(emojiThenTextPair.match(/title=":star:"/g)?.length, 1);
    assert.strictEqual(emojiThenTextPair.match(/title=":sunny:"/g)?.length, 1);
    assert.false(emojiThenTextPair.includes("now"));

    const textThenEmojiPair = rewindOverlapEngine.cook(
      "okay soon :wave: soon :wave: soon"
    );
    assert.true(textThenEmojiPair.startsWith("<p>good <img "));
    assert.strictEqual(textThenEmojiPair.match(/title=":wave:"/g)?.length, 1);
    assert.strictEqual(textThenEmojiPair.match(/title=":sunny:"/g)?.length, 1);
    assert.false(textThenEmojiPair.includes("soon"));

    const singleCharOverlapEngine = build(
      deepMerge({}, rawOpts, {
        watchedWordsReplace: {
          "(?:\\W|^)(say I)(?=\\W|$)": {
            regexp: "say I",
            replacement: "X",
            case_sensitive: false,
          },
          "(?:\\W|^)(I :heart: I)(?=\\W|$)": {
            regexp: "I :heart: I",
            replacement: "Y",
            case_sensitive: false,
          },
          "(?:\\W|^)(film\\S*)(?=\\W|$)": {
            regexp: "film\\S*",
            replacement: "movie",
            case_sensitive: false,
          },
        },
      })
    );

    const singleCharOverlap = singleCharOverlapEngine.cook(
      "say I :heart: I :heart: I"
    );
    assert.true(singleCharOverlap.startsWith("<p>X <img "));
    assert.true(singleCharOverlap.endsWith(" Y</p>"));
    assert.strictEqual(singleCharOverlap.match(/title=":heart:"/g)?.length, 1);

    assert.strictEqual(
      singleCharOverlapEngine.cook("film films!:heart: film"),
      "<p>movie movie movie</p>"
    );

    const unicodeZeroWidthEngine = build(
      deepMerge({}, rawOpts, {
        siteSettings: { watched_words_regular_expressions: true },
        watchedWordsReplace: {
          "((?=\\p{L}))": {
            word: "(?=\\p{L})",
            replacement: "!",
            case_sensitive: false,
          },
        },
      })
    );
    assert.true(
      unicodeZeroWidthEngine
        .cook("中\u{10400} :heart:")
        .startsWith("<p>!中!\u{10400} <img ")
    );
  });

  test("watched words link and replace precedence inside HTML anchors", function (assert) {
    const plainOverlapEngine = build(
      deepMerge({}, rawOpts, {
        watchedWordsReplace: {
          "(?:\\W|^)(lets go)(?=\\W|$)": {
            word: "lets go",
            replacement: ":tada:",
            case_sensitive: false,
          },
          "(?:\\W|^)(go go)(?=\\W|$)": {
            word: "go go",
            replacement: ":rocket:",
            case_sensitive: false,
          },
          "(?:\\W|^)(great now)(?=\\W|$)": {
            word: "great now",
            replacement: "super",
            case_sensitive: false,
          },
          "(?:\\W|^)(now now)(?=\\W|$)": {
            word: "now now",
            replacement: "soon",
            case_sensitive: false,
          },
          "(?:\\W|^)(new york)(?=\\W|$)": {
            word: "new york",
            replacement: ":statue_of_liberty:",
            case_sensitive: false,
          },
        },
        watchedWordsLink: {
          "(?:\\W|^)(york\\S*)(?=\\W|$)": {
            word: "york*",
            replacement: "https://example.com/york",
            case_sensitive: false,
          },
        },
      })
    );

    const plainOverlap = plainOverlapEngine.cook("lets go go go");
    assert.strictEqual(plainOverlap.match(/title=":tada:"/g)?.length, 1);
    assert.strictEqual(plainOverlap.match(/title=":rocket:"/g)?.length, 1);
    assert.false(plainOverlap.includes("go"));

    assert.true(
      plainOverlapEngine
        .cook("great now now now :heart:")
        .startsWith("<p>super soon <img ")
    );

    const replaceAndLink = plainOverlapEngine.cook("new york/yorkshire");
    assert.true(replaceAndLink.includes('title=":statue_of_liberty:"'));
    assert.true(
      replaceAndLink.includes(
        '/<a href="https://example.com/york">yorkshire</a></p>'
      )
    );

    const htmlAnchorEngine = build(
      deepMerge({}, rawOpts, {
        watchedWordsReplace: {
          "(?:\\W|^)(new york)(?=\\W|$)": {
            word: "new york",
            replacement: "NYC",
            case_sensitive: false,
          },
          "(?:\\W|^)(lets go)(?=\\W|$)": {
            word: "lets go",
            replacement: ":tada:",
            case_sensitive: false,
          },
          "(?:\\W|^)(go go\\S*)(?=\\W|$)": {
            word: "go go*",
            replacement: ":rocket:",
            case_sensitive: false,
          },
        },
        watchedWordsLink: {
          "(?:\\W|^)(york\\S*)(?=\\W|$)": {
            word: "york*",
            replacement: "https://example.com/york",
            case_sensitive: false,
          },
        },
      })
    );

    assert.strictEqual(
      htmlAnchorEngine.cook(
        '<a href="https://example.org">new york/yorkshire</a>'
      ),
      '<p><a href="https://example.org">NYC/yorkshire</a></p>'
    );

    const anchorInactiveLinkEngine = build(
      deepMerge({}, rawOpts, {
        watchedWordsReplace: {
          "(?:\\W|^)(new york)(?=\\W|$)": {
            word: "new york",
            replacement: "NYC",
            case_sensitive: false,
          },
          "(?:\\W|^)(great :tada:)(?=\\W|$)": {
            word: "great :tada:",
            replacement: "<b>excellent</b>",
            case_sensitive: false,
            html: true,
          },
        },
        watchedWordsLink: {
          "(?:\\W|^)(very new)(?=\\W|$)": {
            word: "very new",
            replacement: "https://example.com/very-new",
            case_sensitive: false,
          },
        },
      })
    );

    assert.strictEqual(
      anchorInactiveLinkEngine.cook(
        '<a href="https://example.org">very new york</a>'
      ),
      '<p><a href="https://example.org">very NYC</a></p>'
    );
    assert.strictEqual(
      anchorInactiveLinkEngine.cook("very great :tada: today"),
      "<p>very <b>excellent</b> today</p>"
    );
  });

  test("watched words censorship precedence and Unicode boundaries alongside emojis", function (assert) {
    const censorAndBoundaryEngine = build(
      deepMerge({}, rawOpts, {
        censoredRegexp: [
          {
            "(?:(?<![\\p{L}\\p{M}\\p{N}\\p{Pc}])|(?<=[\\u4E00-\\u9FFF])|(?=[\\u4E00-\\u9FFF]))(red watermelon)(?:(?![\\p{L}\\p{M}\\p{N}\\p{Pc}])|(?=[\\u4E00-\\u9FFF])|(?<=[\\u4E00-\\u9FFF]))":
              { case_sensitive: false },
          },
        ],
        watchedWordsReplace: {
          "(?:(?<![\\p{L}\\p{M}\\p{N}\\p{Pc}]))(watermelon)(?:(?![\\p{L}\\p{M}\\p{N}\\p{Pc}]))":
            {
              word: "watermelon",
              replacement: "X",
              case_sensitive: false,
            },
          "(?:(?<![\\p{L}\\p{M}\\p{N}\\p{Pc}]))(cat)(?:(?![\\p{L}\\p{M}\\p{N}\\p{Pc}]))":
            {
              word: "cat",
              replacement: "X",
              case_sensitive: false,
            },
          "(?:(?<![\\p{L}\\p{M}\\p{N}\\p{Pc}]))(a\\S*)(?:(?![\\p{L}\\p{M}\\p{N}\\p{Pc}]))":
            {
              word: "a*",
              replacement: "done",
              case_sensitive: false,
            },
          "(?:(?<![\\p{L}\\p{M}\\p{N}\\p{Pc}]))(xb\\S{0,20}cd :heart:)(?:(?![\\p{L}\\p{M}\\p{N}\\p{Pc}]))":
            {
              word: "xb*cd :heart:",
              replacement: ":smile:",
              case_sensitive: false,
            },
        },
      })
    );

    assert.true(
      censorAndBoundaryEngine
        .cook("watermelon red watermelon :heart:")
        .startsWith(`<p>X ${"\u25a0".repeat(14)} <img `)
    );
    assert.true(
      censorAndBoundaryEngine
        .cook("cat catalog :heart:")
        .startsWith("<p>X catalog <img ")
    );
    assert.true(
      censorAndBoundaryEngine
        .cook("astronomy :heart: :smile:")
        .startsWith("<p>done <img ")
    );
    assert.true(
      censorAndBoundaryEngine
        .cook(`xb${"\u{10400}".repeat(11)}cd :heart:`)
        .includes('title=":smile:"')
    );

    const lookaroundCensorEngine = build(
      deepMerge({}, rawOpts, {
        siteSettings: { watched_words_regular_expressions: true },
        censoredRegexp: [
          { "(red(?= watermelon))": { case_sensitive: false } },
          { "((?<=berry )blue)": { case_sensitive: false } },
        ],
        watchedWordsReplace: {
          "(watermelon)": {
            word: "watermelon",
            replacement: "X",
            case_sensitive: false,
          },
          "(berry)": {
            word: "berry",
            replacement: "Y",
            case_sensitive: false,
          },
        },
      })
    );

    assert.true(
      lookaroundCensorEngine
        .cook("watermelon red watermelon :heart:")
        .startsWith(`<p>X ${"\u25a0".repeat(3)} X <img `)
    );
    assert.true(
      lookaroundCensorEngine
        .cook("berry blue :heart:")
        .startsWith(`<p>Y ${"\u25a0".repeat(4)} <img `)
    );

    const emojiShortcodeCensorEngine = build(
      deepMerge({}, rawOpts, {
        censoredRegexp: [
          {
            "(?:(?<![\\p{L}\\p{M}\\p{N}\\p{Pc}]))(heart)(?:(?![\\p{L}\\p{M}\\p{N}\\p{Pc}]))":
              { case_sensitive: false },
          },
          {
            "(?:(?<![\\p{L}\\p{M}\\p{N}\\p{Pc}]))(tada)(?:(?![\\p{L}\\p{M}\\p{N}\\p{Pc}]))":
              { case_sensitive: false },
          },
        ],
        watchedWordsReplace: {
          "(?:(?<![\\p{L}\\p{M}\\p{N}\\p{Pc}]))(:heart:)(?:(?![\\p{L}\\p{M}\\p{N}\\p{Pc}]))":
            {
              word: ":heart:",
              replacement: ":star:",
              case_sensitive: false,
            },
          "(?:(?<![\\p{L}\\p{M}\\p{N}\\p{Pc}]))(great :tada:)(?:(?![\\p{L}\\p{M}\\p{N}\\p{Pc}]))":
            {
              word: "great :tada:",
              replacement: "excellent :star:",
              case_sensitive: false,
            },
        },
      })
    );

    const cookedHeartPair = emojiShortcodeCensorEngine.cook("heart :heart:");
    assert.true(cookedHeartPair.startsWith(`<p>${"\u25a0".repeat(5)} <img `));
    assert.true(cookedHeartPair.includes('title=":star:"'));
    assert.false(cookedHeartPair.includes('title=":heart:"'));

    const cookedTadaPhrase = emojiShortcodeCensorEngine.cook("great :tada:");
    assert.true(cookedTadaPhrase.startsWith("<p>excellent <img "));
    assert.true(cookedTadaPhrase.includes('title=":star:"'));
    assert.false(cookedTadaPhrase.includes('title=":tada:"'));
  });

  test("watched words single-pass censorship, feature overrides, and lookarounds alongside emojis", function (assert) {
    const singlePassCensorEngine = build(
      deepMerge({}, rawOpts, {
        siteSettings: {
          enable_inline_emoji_translation: false,
          watched_words_regular_expressions: true,
        },
        censoredRegexp: [
          { "(blue(?! red)|red)": { case_sensitive: false } },
          { "(secret|green sky)": { case_sensitive: false } },
        ],
        watchedWordsReplace: {
          "(unused)": {
            word: "unused",
            replacement: "other",
            case_sensitive: false,
          },
          "((?<=go )teal)": {
            word: "(?<=go )teal",
            replacement: "green",
            case_sensitive: false,
          },
        },
      })
    );

    assert.true(
      singlePassCensorEngine
        .cook("blue red :heart:")
        .startsWith(`<p>blue ${"\u25a0".repeat(3)} <img `)
    );
    assert.strictEqual(
      singlePassCensorEngine.cook("before red:heart: today"),
      `<p>before ${"\u25a0".repeat(3)}:heart: today</p>`
    );
    assert.true(
      singlePassCensorEngine
        .cook("secret go teal sky :heart:")
        .startsWith(`<p>${"\u25a0".repeat(6)} go ${"\u25a0".repeat(9)} <img `)
    );

    const emojiOnlyEngine = build(
      deepMerge({}, rawOpts, {
        featuresOverride: ["emoji"],
        censoredRegexp: [{ "(red)": { case_sensitive: false } }],
        watchedWordsReplace: {
          "(unused)": {
            word: "unused",
            replacement: "other",
            case_sensitive: false,
          },
        },
      })
    );

    assert.true(emojiOnlyEngine.cook("red :heart:").startsWith("<p>red <img "));

    const negativeLookaroundEngine = build(
      deepMerge({}, rawOpts, {
        siteSettings: { watched_words_regular_expressions: true },
        censoredRegexp: [{ "(secret)": { case_sensitive: false } }],
        watchedWordsReplace: {
          "((?<!secret )NY)": {
            word: "(?<!secret )NY",
            replacement: "NY City",
            case_sensitive: false,
          },
          "(tag(?! secret))": {
            word: "tag(?! secret)",
            replacement: "<b>label</b>",
            case_sensitive: false,
            html: true,
          },
        },
      })
    );

    const cookedNegSingle = negativeLookaroundEngine.cook("secret NY :heart:");
    assert.true(
      cookedNegSingle.startsWith(`<p>${"\u25a0".repeat(6)} NY City <img `)
    );
    assert.false(cookedNegSingle.includes("NY City City"));

    const cookedNegLink = negativeLookaroundEngine.cook(
      "[:heart: secret NY](https://example.org)"
    );
    assert.true(cookedNegLink.includes(`${"\u25a0".repeat(6)} NY</a>`));
    assert.false(cookedNegLink.includes("NY City"));

    assert.true(
      negativeLookaroundEngine
        .cook("tag secret :heart:")
        .startsWith(`<p><b>label</b> ${"\u25a0".repeat(6)} <img `)
    );
  });

  test("watched words denied emoji boundaries and punctuation or anchored alternatives beside censored words", function (assert) {
    const deniedBoundaryEngine = build(
      deepMerge({}, rawOpts, {
        emojiDenyList: ["smile"],
        censoredRegexp: [
          {
            "(?:(?<![\\p{L}\\p{M}\\p{N}\\p{Pc}]))(red)(?:(?![\\p{L}\\p{M}\\p{N}\\p{Pc}]))":
              { case_sensitive: false },
          },
        ],
        watchedWordsReplace: {
          "(?:(?<![\\p{L}\\p{M}\\p{N}\\p{Pc}]))(unused)(?:(?![\\p{L}\\p{M}\\p{N}\\p{Pc}]))":
            {
              word: "unused",
              replacement: "other",
              case_sensitive: false,
            },
        },
      })
    );

    assert.true(
      deniedBoundaryEngine
        .cook("red:smile:wood :heart:")
        .startsWith("<p>redwood <img ")
    );

    const nestedDeniedEngine = build(
      deepMerge({}, rawOpts, {
        emojiDenyList: ["heart", "smile"],
        censoredRegexp: [
          {
            "(?:(?<![\\p{L}\\p{M}\\p{N}\\p{Pc}]))(red)(?:(?![\\p{L}\\p{M}\\p{N}\\p{Pc}]))":
              { case_sensitive: false },
          },
        ],
        watchedWordsReplace: {
          "(?:(?<![\\p{L}\\p{M}\\p{N}\\p{Pc}]))(foo)(?:(?![\\p{L}\\p{M}\\p{N}\\p{Pc}]))":
            {
              word: "foo",
              replacement: "bar",
              case_sensitive: false,
            },
        },
      })
    );

    assert.true(
      nestedDeniedEngine
        .cook("foo red:sm:heart:ile:wood :star:")
        .startsWith("<p>bar redwood <img ")
    );

    const optionalPunctEngine = build(
      deepMerge({}, rawOpts, {
        siteSettings: { watched_words_regular_expressions: true },
        censoredRegexp: [{ "(secret)": { case_sensitive: false } }],
        watchedWordsReplace: {
          "((?:\\W{3} )?news :heart:(?: \\W{3})?)": {
            word: "(?:\\W{3} )?news :heart:(?: \\W{3})?",
            replacement: ":star:",
            case_sensitive: false,
          },
        },
      })
    );

    const cookedPrefixPunct = optionalPunctEngine.cook("secret news :heart:");
    assert.true(cookedPrefixPunct.startsWith(`<p>${"\u25a0".repeat(6)} <img `));
    assert.true(cookedPrefixPunct.includes('title=":star:"'));
    assert.false(cookedPrefixPunct.includes('title=":heart:"'));

    const cookedSuffixPunct = optionalPunctEngine.cook("news :heart: secret");
    assert.true(cookedSuffixPunct.includes('title=":star:"'));
    assert.true(cookedSuffixPunct.includes(`> ${"\u25a0".repeat(6)}</p>`));
    assert.false(cookedSuffixPunct.includes('title=":heart:"'));

    const anchoredAlternativeEngine = build(
      deepMerge({}, rawOpts, {
        siteSettings: { watched_words_regular_expressions: true },
        censoredRegexp: [{ "(secret)": { case_sensitive: false } }],
        watchedWordsReplace: {
          "(^\\s*big news :heart:|news :heart:)": {
            word: "^\\s*big news :heart:|news :heart:",
            replacement: ":star:",
            case_sensitive: false,
          },
          "(hot :smile: today\\s*$|hot :smile:)": {
            word: "hot :smile: today\\s*$|hot :smile:",
            replacement: ":sunny:",
            case_sensitive: false,
          },
        },
      })
    );

    const cookedAnchoredStart = anchoredAlternativeEngine.cook(
      "secret big news :heart:"
    );
    assert.true(
      cookedAnchoredStart.startsWith(`<p>${"\u25a0".repeat(6)} big <img `)
    );
    assert.true(cookedAnchoredStart.includes('title=":star:"'));
    assert.false(cookedAnchoredStart.includes('title=":heart:"'));

    const cookedAnchoredEnd = anchoredAlternativeEngine.cook(
      "hot :smile: today secret"
    );
    assert.true(cookedAnchoredEnd.includes('title=":sunny:"'));
    assert.true(cookedAnchoredEnd.includes(` today ${"\u25a0".repeat(6)}</p>`));
    assert.false(cookedAnchoredEnd.includes('title=":smile:"'));

    const consumingClassEngine = build(
      deepMerge({}, rawOpts, {
        siteSettings: { watched_words_regular_expressions: true },
        censoredRegexp: [
          { "(_id)": { case_sensitive: false } },
          { "(private note)": { case_sensitive: false } },
          { "(秘密)": { case_sensitive: false } },
        ],
        watchedWordsReplace: {
          "(news :heart:(?: \\W+)?)": {
            word: "news :heart:(?: \\W+)?",
            replacement: ":star:",
            case_sensitive: false,
          },
          "(note :smile:(?: \\S+!)?)": {
            word: "note :smile:(?: \\S+!)?",
            replacement: ":sunny:",
            case_sensitive: false,
          },
          "(info :tada:(?: [^\u4e00-\u9fa5]+)?)": {
            word: "info :tada:(?: [^\u4e00-\u9fa5]+)?",
            replacement: ":rocket:",
            case_sensitive: false,
          },
        },
      })
    );

    const cookedUnderscore = consumingClassEngine.cook("news :heart: _id");
    assert.true(cookedUnderscore.includes('title=":star:"'));
    assert.true(cookedUnderscore.includes(`> ${"\u25a0".repeat(3)}</p>`));
    assert.false(cookedUnderscore.includes('title=":heart:"'));

    const cookedSpace = consumingClassEngine.cook("note :smile: private note!");
    assert.true(cookedSpace.includes('title=":sunny:"'));
    assert.true(cookedSpace.includes(`> ${"\u25a0".repeat(12)}!</p>`));
    assert.false(cookedSpace.includes('title=":smile:"'));

    const cookedHan = consumingClassEngine.cook("info :tada: 秘密");
    assert.true(cookedHan.includes('title=":rocket:"'));
    assert.true(cookedHan.includes(`> ${"\u25a0".repeat(2)}</p>`));
    assert.false(cookedHan.includes('title=":tada:"'));

    const contextualSuffixEngine = build(
      deepMerge({}, rawOpts, {
        siteSettings: { watched_words_regular_expressions: true },
        censoredRegexp: [{ "(secret)": { case_sensitive: false } }],
        watchedWordsReplace: {
          "(\\bnews :heart:(?: \\W{3})?)": {
            word: "\\bnews :heart:(?: \\W{3})?",
            replacement: ":star:",
            case_sensitive: false,
          },
          "(note :smile:(?: \\W{3})?|(?<=big )sale)": {
            word: "note :smile:(?: \\W{3})?|(?<=big )sale",
            replacement: ":sunny:",
            case_sensitive: false,
          },
          "(^\\s*big info :tada:|\\binfo :tada:)": {
            word: "^\\s*big info :tada:|\\binfo :tada:",
            replacement: ":rocket:",
            case_sensitive: false,
          },
        },
      })
    );

    const cookedBoundarySuffix = contextualSuffixEngine.cook(
      "news :heart: secret"
    );
    assert.true(cookedBoundarySuffix.includes('title=":star:"'));
    assert.true(cookedBoundarySuffix.includes(`> ${"\u25a0".repeat(6)}</p>`));
    assert.false(cookedBoundarySuffix.includes('title=":heart:"'));

    const cookedAltSuffix = contextualSuffixEngine.cook("note :smile: secret");
    assert.true(cookedAltSuffix.includes('title=":sunny:"'));
    assert.true(cookedAltSuffix.includes(`> ${"\u25a0".repeat(6)}</p>`));
    assert.false(cookedAltSuffix.includes('title=":smile:"'));

    const cookedAnchoredBoundary = contextualSuffixEngine.cook(
      "secret big info :tada:"
    );
    assert.true(
      cookedAnchoredBoundary.startsWith(`<p>${"\u25a0".repeat(6)} big <img `)
    );
    assert.true(cookedAnchoredBoundary.includes('title=":rocket:"'));
    assert.false(cookedAnchoredBoundary.includes('title=":tada:"'));
  });

  test("watched words dense replacements and regexp fallbacks beside emojis", function (assert) {
    const htmlAnchorEngine = build(
      deepMerge({}, rawOpts, {
        watchedWordsReplace: {
          "(?:\\W|^)(lets go)(?=\\W|$)": {
            word: "lets go",
            replacement: ":tada:",
            case_sensitive: false,
          },
          "(?:\\W|^)(go go\\S*)(?=\\W|$)": {
            word: "go go*",
            replacement: ":rocket:",
            case_sensitive: false,
          },
        },
      })
    );

    const goHeart = htmlAnchorEngine.cook("lets go go go!:heart:");
    assert.strictEqual(goHeart.match(/title=":tada:"/g)?.length, 1);
    assert.strictEqual(goHeart.match(/title=":rocket:"/g)?.length, 1);
    assert.false(goHeart.includes('title=":heart:"'));

    const linkCapOverlapEngine = build(
      deepMerge({}, rawOpts, {
        watchedWordsReplace: {
          "(?:\\W|^)(new book)(?=\\W|$)": {
            word: "new book",
            replacement: "NYC",
            case_sensitive: false,
          },
        },
        watchedWordsLink: {
          "(?:\\W|^)(book)(?=\\W|$)": {
            word: "book",
            replacement: "https://example.com/books",
            case_sensitive: false,
          },
        },
      })
    );

    const splitBooks = `${Array(60).fill("book").join(" ")} new book ${Array(60)
      .fill("book")
      .join(" ")} :heart:`;
    const cookedSplitBooks = linkCapOverlapEngine.cook(splitBooks);
    assert.strictEqual(
      cookedSplitBooks.match(/href="https:\/\/example\.com\/books"/g)?.length,
      100
    );
    assert.true(cookedSplitBooks.includes(" NYC "));

    const partialCutOverlapEngine = build(
      deepMerge({}, rawOpts, {
        siteSettings: { watched_words_regular_expressions: true },
        watchedWordsReplace: {
          "(very big)": {
            word: "very big",
            replacement: ":tada:",
            case_sensitive: false,
          },
          "(BIG NEWS :heart|news :heart: :smile:)": {
            word: "BIG NEWS :heart|news :heart: :smile:",
            replacement: ":rocket:",
            case_sensitive: false,
          },
        },
      })
    );

    const cookedWithoutWinner = partialCutOverlapEngine.cook(
      "big news :heart: :smile:"
    );
    assert.true(cookedWithoutWinner.startsWith("<p>big <img "));
    assert.strictEqual(
      cookedWithoutWinner.match(/title=":rocket:"/g)?.length,
      1
    );
    assert.false(cookedWithoutWinner.includes("news"));

    const cookedPartialOverlap = partialCutOverlapEngine.cook(
      "very big news :heart: :smile:"
    );
    assert.strictEqual(
      cookedPartialOverlap.match(/title=":tada:"/g)?.length,
      1
    );
    assert.strictEqual(
      cookedPartialOverlap.match(/title=":rocket:"/g)?.length,
      1
    );
    assert.false(cookedPartialOverlap.includes("news"));

    const suffixBesideEmojiEngine = build(
      deepMerge({}, rawOpts, {
        watchedWordsReplace: {
          "(?:\\W|^)((?:(?<!\\S)\\S*|(?<=\\S)\\w*)cat)(?=\\W|$)": {
            word: "*cat",
            replacement: "animal",
            case_sensitive: false,
          },
        },
      })
    );

    const cookedCatBang = suffixBesideEmojiEngine.cook("bobcat!:CAT:");
    assert.true(cookedCatBang.startsWith("<p>animal!<img "));
    assert.true(cookedCatBang.includes('title=":cat:"'));

    const cookedCatSlash = suffixBesideEmojiEngine.cook("bobcat/:CAT:");
    assert.true(cookedCatSlash.startsWith("<p>animal/<img "));
    assert.true(cookedCatSlash.includes('title=":cat:"'));

    const cookedDoubleCat = suffixBesideEmojiEngine.cook("bobcat!:CAT::CAT:");
    assert.true(cookedDoubleCat.startsWith("<p>animal!<img "));
    assert.strictEqual(cookedDoubleCat.match(/title=":cat:"/g)?.length, 2);

    const emojiSpanningSuffixEngine = build(
      deepMerge({}, rawOpts, {
        watchedWordsReplace: {
          "(?:\\W|^)(hello :dog: (?:(?<!\\S)\\S*|(?<=\\S)\\w*)cat)(?=\\W|$)": {
            word: "hello :dog: *cat",
            replacement: "animal",
            case_sensitive: false,
          },
        },
      })
    );

    const cookedTripleCat = emojiSpanningSuffixEngine.cook(
      "hello :dog: bobcat!:CAT::CAT::CAT:"
    );
    assert.true(cookedTripleCat.startsWith("<p>animal!<img "));
    assert.strictEqual(cookedTripleCat.match(/title=":cat:"/g)?.length, 3);

    const lookbehindFallbackEngine = build(
      deepMerge({}, rawOpts, {
        siteSettings: { watched_words_regular_expressions: true },
        watchedWordsReplace: {
          "(cat!:dog|(?<!red )cat!)": {
            word: "cat!:dog|(?<!red )cat!",
            replacement: "pet!",
            case_sensitive: false,
          },
          "(fox!:dog|(?<=red )fox!)": {
            word: "fox!:dog|(?<=red )fox!",
            replacement: "vixen!",
            case_sensitive: false,
          },
          "(owl!:DOG|owl!(?=:dog:))": {
            word: "owl!:DOG|owl!(?=:dog:)",
            replacement: "bird!",
            case_sensitive: false,
          },
          "(bat!:DOG|bat!(?=:$))": {
            word: "bat!:DOG|bat!(?=:$)",
            replacement: "wing!",
            case_sensitive: false,
          },
          "(A.* :heart|idea :heart: :smile:)": {
            word: "A.* :heart|idea :heart: :smile:",
            replacement: ":rocket:",
            case_sensitive: false,
          },
          "(X+ news :heart|news :heart: :smile:)": {
            word: "X+ news :heart|news :heart: :smile:",
            replacement: ":rocket:",
            case_sensitive: false,
          },
        },
      })
    );

    assert.true(
      lookbehindFallbackEngine
        .cook("red cat!:DOG:")
        .startsWith("<p>red cat!<img ")
    );
    assert.true(
      lookbehindFallbackEngine
        .cook("red fox!:DOG:")
        .startsWith("<p>red vixen!<img ")
    );
    assert.true(
      lookbehindFallbackEngine.cook("owl!:dog:").startsWith("<p>bird!<img ")
    );
    assert.true(
      lookbehindFallbackEngine.cook("bat!:dog:").startsWith("<p>bat!<img ")
    );
    const cookedBadIdea = lookbehindFallbackEngine.cook(
      "a bad idea :heart: :smile:"
    );
    assert.true(cookedBadIdea.startsWith("<p>a bad <img "));
    assert.strictEqual(cookedBadIdea.match(/title=":rocket:"/g)?.length, 1);
    const cookedLongRun = lookbehindFallbackEngine.cook(
      `${"x".repeat(40)} news :heart: :smile:`
    );
    assert.strictEqual(cookedLongRun.match(/title=":rocket:"/g)?.length, 1);
    assert.false(cookedLongRun.includes("news"));
  });

  test("watched words contextual assertions preserve emoji context and disjoint censorship", function (assert) {
    const clubEngine = build(
      deepMerge({}, rawOpts, {
        siteSettings: { watched_words_regular_expressions: true },
        censoredRegexp: [{ "(note)": { case_sensitive: false } }],
        watchedWordsReplace: {
          "(\\b(?:book )?club :heart:)": {
            word: "\\b(?:book )?club :heart:",
            replacement: ":star:",
            case_sensitive: false,
          },
        },
      })
    );

    const cookedNotebook = clubEngine.cook("notebook club :heart:");
    assert.true(cookedNotebook.startsWith("<p>■■■■book <img "));
    assert.true(cookedNotebook.includes('title=":star:"'));
    assert.false(cookedNotebook.includes('title=":heart:"'));

    const flankedEngine = build(
      deepMerge({}, rawOpts, {
        siteSettings: { watched_words_regular_expressions: true },
        censoredRegexp: [{ "(secret|123)": { case_sensitive: false } }],
        watchedWordsReplace: {
          "(^\\s*big news :heart:|\\bnews :heart:(?: \\W{3})?)": {
            word: "^\\s*big news :heart:|\\bnews :heart:(?: \\W{3})?",
            replacement: ":star:",
            case_sensitive: false,
          },
          "(tag(?= :heart:))": {
            word: "tag(?= :heart:)",
            replacement: "label",
            case_sensitive: false,
          },
          "((?<!old )note :smile:(?: \\D+)?)": {
            word: "(?<!old )note :smile:(?: \\D+)?",
            replacement: ":sunny:",
            case_sensitive: false,
          },
        },
      })
    );

    const cookedFlanked = flankedEngine.cook("secret big news :heart: secret");
    assert.true(cookedFlanked.startsWith("<p>■■■■■■ big <img "));
    assert.true(cookedFlanked.includes('title=":star:"'));
    assert.true(cookedFlanked.endsWith(" ■■■■■■</p>"));

    const cookedAhead = flankedEngine.cook("secret tag :heart:");
    assert.true(cookedAhead.startsWith("<p>■■■■■■ label <img "));
    assert.true(cookedAhead.includes('title=":heart:"'));

    const cookedDigits = flankedEngine.cook("note :smile: 123");
    assert.true(cookedDigits.includes('title=":sunny:"'));
    assert.true(cookedDigits.endsWith(" ■■■</p>"));
    assert.false(cookedDigits.includes('title=":smile:"'));

    const resumeOverlapEngine = build(
      deepMerge({}, rawOpts, {
        censoredRegexp: [
          {
            "(?:[^\\p{L}\\p{N}]|^)(red go|blue sky)(?=[^\\p{L}\\p{N}]|$)": {
              case_sensitive: false,
            },
          },
        ],
        watchedWordsReplace: {
          "(?:[^\\p{L}\\p{N}]|^)(go go)(?=[^\\p{L}\\p{N}]|$)": {
            word: "go go",
            replacement: "blue",
            case_sensitive: false,
          },
          "(?:[^\\p{L}\\p{N}]|^)(go :heart: go)(?=[^\\p{L}\\p{N}]|$)": {
            word: "go :heart: go",
            replacement: ":star:",
            case_sensitive: false,
          },
        },
      })
    );

    const cookedFormed = resumeOverlapEngine.cook("red go go go sky :heart:");
    assert.true(cookedFormed.startsWith("<p>■■■■■■ ■■■■■■■■ <img "));
    assert.true(cookedFormed.includes('title=":heart:"'));

    const cookedEmojiOverlap = resumeOverlapEngine.cook(
      "red go :heart: go :heart: go"
    );
    assert.true(cookedEmojiOverlap.startsWith("<p>■■■■■■ <img "));
    assert.strictEqual(cookedEmojiOverlap.match(/title=":heart:"/g)?.length, 1);
    assert.strictEqual(cookedEmojiOverlap.match(/title=":star:"/g)?.length, 1);
    assert.false(cookedEmojiOverlap.includes("go"));

    const gapWildcardEngine = build(
      deepMerge({}, rawOpts, {
        censoredRegexp: [
          {
            "(?:[^\\p{L}\\p{N}]|^)(red|bluecat|green)(?=[^\\p{L}\\p{N}]|$)": {
              case_sensitive: false,
            },
          },
        ],
        watchedWordsReplace: {
          "((?:(?<!\\S)\\S*|(?<=\\S)[\\p{L}\\p{N}_]*)cat)(?=[^\\p{L}\\p{N}]|$)":
            {
              word: "*cat",
              replacement: "green",
              case_sensitive: false,
            },
        },
      })
    );

    const cookedGapWildcard = gapWildcardEngine.cook(
      "red/bobcat/bluecat :heart:"
    );
    assert.true(cookedGapWildcard.startsWith("<p>■■■/■■■■■/■■■■■■■ <img "));
    assert.true(cookedGapWildcard.includes('title=":heart:"'));

    const gapRegexpEngine = build(
      deepMerge({}, rawOpts, {
        siteSettings: { watched_words_regular_expressions: true },
        censoredRegexp: [{ "(red|green|blue sky)": { case_sensitive: false } }],
        watchedWordsReplace: {
          "(red .* green|go)": {
            word: "red .* green|go",
            replacement: "blue",
            case_sensitive: false,
          },
          "(red .* green|news :heart:|endtag\\s*$)": {
            word: "red .* green|news :heart:|endtag\\s*$",
            replacement: ":star:",
            case_sensitive: false,
          },
        },
      })
    );

    const cookedGapRegexp = gapRegexpEngine.cook("red go sky green :heart:");
    assert.true(cookedGapRegexp.startsWith("<p>■■■ ■■■■■■■■ ■■■■■ <img "));

    const cookedGapEmoji = gapRegexpEngine.cook("red news :heart: green");
    assert.true(cookedGapEmoji.startsWith("<p>■■■ <img "));
    assert.true(cookedGapEmoji.includes('title=":star:"'));
    assert.true(cookedGapEmoji.endsWith(" ■■■■■</p>"));

    const cookedGapAnchor = gapRegexpEngine.cook("red endtag green :heart:");
    assert.true(cookedGapAnchor.startsWith("<p>■■■ endtag ■■■■■ <img "));
    assert.false(cookedGapAnchor.includes('title=":star:"'));

    const namedCaptureEngine = build(
      deepMerge({}, rawOpts, {
        siteSettings: { watched_words_regular_expressions: true },
        censoredRegexp: [{ "(red|green|blue sky)": { case_sensitive: false } }],
        watchedWordsReplace: {
          "((?<price$>USD))": {
            word: "(?<price$>USD)",
            replacement: "DOLLARS",
            case_sensitive: false,
          },
          "(red .* green|go(?= sky \\S))": {
            word: "red .* green|go(?= sky \\S)",
            replacement: "blue",
            case_sensitive: false,
          },
          "(red .* green|news :heart:(?!\\s+\\S)|news :heart: go\\b)": {
            word: "red .* green|news :heart:(?!\\s+\\S)|news :heart: go\\b",
            replacement: ":star:",
            case_sensitive: false,
          },
        },
      })
    );

    assert.strictEqual(
      namedCaptureEngine.cook("ordinary words"),
      "<p>ordinary words</p>"
    );
    assert.true(
      namedCaptureEngine
        .cook("red go sky green :heart:")
        .startsWith("<p>■■■ ■■■■■■■■ ■■■■■ <img ")
    );
    const cookedNegLookahead = namedCaptureEngine.cook(
      "red news :heart: green"
    );
    assert.true(cookedNegLookahead.startsWith("<p>■■■ news <img "));
    assert.false(cookedNegLookahead.includes('title=":star:"'));
    const cookedWordBoundary = namedCaptureEngine.cook(
      "red news :heart: gogreen"
    );
    assert.true(cookedWordBoundary.startsWith("<p>■■■ news <img "));
    assert.true(cookedWordBoundary.endsWith(" go■■■■■</p>"));
    assert.false(cookedWordBoundary.includes('title=":star:"'));

    const sameStartAndLengthEngine = build(
      deepMerge({}, rawOpts, {
        siteSettings: { watched_words_regular_expressions: true },
        censoredRegexp: [
          {
            "(green|blue sky|ticket|New York City|red)": {
              case_sensitive: false,
            },
          },
        ],
        watchedWordsReplace: {
          "(go sky green|go)": {
            word: "go sky green|go",
            replacement: "blue",
            case_sensitive: true,
          },
          "(.{1,64} for NY City ticket|NY)": {
            word: ".{1,64} for NY City ticket|NY",
            replacement: "New York",
            case_sensitive: true,
          },
          "(red .* green|news :heart:)": {
            word: "red .* green|news :heart:",
            replacement: ":star:",
            case_sensitive: true,
          },
        },
      })
    );

    assert.true(
      sameStartAndLengthEngine
        .cook("go sky green :heart:")
        .startsWith("<p>■■■■■■■■ ■■■■■ <img ")
    );
    assert.true(
      sameStartAndLengthEngine
        .cook(
          "We have a few early morning trains leaving for NY City ticket :heart:"
        )
        .startsWith(
          "<p>We have a few early morning trains leaving for ■■■■■■■■■■■■■ ■■■■■■ <img "
        )
    );
    const cookedManyStars = sameStartAndLengthEngine.cook(
      `${"red news :heart: ".repeat(100)}green`
    );
    assert.strictEqual(cookedManyStars.match(/title=":star:"/g)?.length, 100);
    assert.false(cookedManyStars.includes('title=":heart:"'));

    const multiCensorLookaheadEngine = build(
      deepMerge({}, rawOpts, {
        siteSettings: { watched_words_regular_expressions: true },
        censoredRegexp: [
          { "(red|amber|green|blue sky)": { case_sensitive: false } },
        ],
        watchedWordsReplace: {
          "(red .* green|go(?= sky \\S+ \\S+))": {
            word: "red .* green|go(?= sky \\S+ \\S+)",
            replacement: "blue",
            case_sensitive: true,
          },
          "(top .* green|news :heart:(?= green))": {
            word: "top .* green|news :heart:(?= green)",
            replacement: ":star:",
            case_sensitive: true,
          },
          "(top .* green|note :smile:(?! green))": {
            word: "top .* green|note :smile:(?! green)",
            replacement: ":sunny:",
            case_sensitive: true,
          },
        },
      })
    );

    assert.strictEqual(
      multiCensorLookaheadEngine.cook("red go sky amber green :heart:"),
      multiCensorLookaheadEngine.cook("RED go sky amber green :heart:")
    );
    assert.true(
      multiCensorLookaheadEngine
        .cook("top news :heart: green")
        .includes('title=":star:"')
    );
    const cookedTopNeg = multiCensorLookaheadEngine.cook(
      `top ${"note :smile: ".repeat(28)}green`
    );
    assert.strictEqual(cookedTopNeg.match(/title=":sunny:"/g)?.length, 27);
    assert.strictEqual(cookedTopNeg.match(/title=":smile:"/g)?.length, 1);

    const namedBackrefEngine = build(
      deepMerge({}, rawOpts, {
        siteSettings: {
          watched_words_regular_expressions: true,
        },
        censoredRegexp: [{ "(green)": { case_sensitive: false } }],
        watchedWordsReplace: {
          "((?<price>USD) \\k<price>|(?<unit>kg) \\k<price>(?=bag+))": {
            word: "(?<price>USD) \\k<price>|(?<unit>kg) \\k<price>(?=bag+)",
            replacement: "DOLLARS",
            case_sensitive: true,
          },
          "((?<color>blue)|news :heart: green|news :heart:\\k<color>(?= +green))":
            {
              word: "(?<color>blue)|news :heart: green|news :heart:\\k<color>(?= +green)",
              replacement: ":star:",
              case_sensitive: true,
            },
        },
      })
    );

    assert.strictEqual(
      namedBackrefEngine.cook("ordinary text"),
      "<p>ordinary text</p>"
    );
    const cookedNamedBackref = namedBackrefEngine.cook("news :heart: green");
    assert.true(cookedNamedBackref.includes('title=":star:"'));
    assert.false(cookedNamedBackref.includes('title=":heart:"'));

    const boundaryZeroWidthEngine = build(
      deepMerge({}, rawOpts, {
        siteSettings: {
          watched_words_regular_expressions: true,
        },
        censoredRegexp: [{ "(green)": { case_sensitive: false } }],
        watchedWordsReplace: {
          "(news .*green|(?=green +end))": {
            word: "news .*green|(?=green +end)",
            replacement: ":star:",
            case_sensitive: true,
          },
        },
      })
    );

    const cookedBoundaryZeroWidth = boundaryZeroWidthEngine.cook(
      "news :heart: green end"
    );
    assert.true(cookedBoundaryZeroWidth.includes('title=":heart:"'));
    assert.true(cookedBoundaryZeroWidth.includes('title=":star:"'));
    assert.true(cookedBoundaryZeroWidth.includes(`${"\u25a0".repeat(5)} end`));

    const adjacentCensorEngine = build(
      deepMerge({}, rawOpts, {
        siteSettings: {
          watched_words_regular_expressions: true,
        },
        censoredRegexp: [
          { "(red[ ])": { case_sensitive: false } },
          { "(green)": { case_sensitive: false } },
        ],
        watchedWordsReplace: {
          "((?=green +end))": {
            word: "(?=green +end)",
            replacement: ":star:",
            case_sensitive: true,
          },
        },
      })
    );
    const cookedAdjacentCensor = adjacentCensorEngine.cook(
      "red green end :heart:"
    );
    assert.true(
      cookedAdjacentCensor.startsWith(`<p>${"\u25a0".repeat(4)}<img `)
    );
    assert.true(cookedAdjacentCensor.includes('title=":star:"'));
    assert.true(cookedAdjacentCensor.includes(`${"\u25a0".repeat(5)} end `));

    const literalSquareCensorEngine = build(
      deepMerge({}, rawOpts, {
        siteSettings: {
          watched_words_regular_expressions: true,
        },
        censoredRegexp: [{ "(red.green)": { case_sensitive: false } }],
        watchedWordsReplace: {
          "((?<=red)\u25a0(?=green))": {
            word: "(?<=red)\u25a0(?=green)",
            replacement: "FLAG",
            case_sensitive: true,
          },
        },
      })
    );
    const cookedLiteralSquare = literalSquareCensorEngine.cook(
      "red\u25a0green :heart:"
    );
    assert.true(
      cookedLiteralSquare.startsWith(`<p>${"\u25a0".repeat(9)} <img `)
    );
    assert.false(cookedLiteralSquare.includes("FLAG"));

    const assertionCaptureCensorEngine = build(
      deepMerge({}, rawOpts, {
        siteSettings: {
          watched_words_regular_expressions: true,
        },
        censoredRegexp: [{ "(?=(cat))": { case_sensitive: false } }],
      })
    );
    assert.strictEqual(
      assertionCaptureCensorEngine.cook("a cat"),
      `<p>a ${"\u25a0".repeat(3)}</p>`
    );

    const quantifiedLookbehindEngine = build(
      deepMerge({}, rawOpts, {
        siteSettings: {
          watched_words_regular_expressions: true,
        },
        censoredRegexp: [{ "(x)": { case_sensitive: false } }],
        watchedWordsReplace: {
          "((?<=(?:b+a){2})go(?: x)?(?= +\\S))": {
            word: "(?<=(?:b+a){2})go(?: x)?(?= +\\S)",
            replacement: "OK",
            case_sensitive: true,
          },
        },
      })
    );
    const cookedQuantifiedLookbehind = quantifiedLookbehindEngine.cook(
      "babbbbbbbbbbago x :heart:"
    );
    assert.true(
      cookedQuantifiedLookbehind.startsWith(
        `<p>babbbbbbbbbbaOK ${"\u25a0"} <img `
      )
    );

    for (const [pattern, input, expectedPrefix] of [
      ["(?=(cat))", "a cat", "<p>a dog"],
      ["(?<=(cat))", "a cat", "<p>a dog"],
      ["go (go)", "go go", "<p>go dog"],
    ]) {
      const replaceEngine = build(
        deepMerge({}, rawOpts, {
          siteSettings: { watched_words_regular_expressions: true },
          watchedWordsReplace: {
            [pattern]: {
              word: pattern,
              replacement: "dog",
              case_sensitive: true,
            },
          },
        })
      );
      assert.strictEqual(replaceEngine.cook(input), `${expectedPrefix}</p>`);
      assert.true(
        replaceEngine
          .cook(`${input} :heart:`)
          .startsWith(`${expectedPrefix} <img `)
      );

      const linkEngine = build(
        deepMerge({}, rawOpts, {
          siteSettings: { watched_words_regular_expressions: true },
          watchedWordsLink: {
            [pattern]: {
              word: pattern,
              replacement: "https://example.com",
              case_sensitive: true,
            },
          },
        })
      );
      const expectedLinkText = pattern === "go (go)" ? "go" : "cat";
      const expectedLinkPrefix = pattern === "go (go)" ? "<p>go " : "<p>a ";
      assert.strictEqual(
        linkEngine.cook(input),
        `${expectedLinkPrefix}<a href="https://example.com">${expectedLinkText}</a></p>`
      );
    }

    for (const [pattern, replacement, input, expectedStart] of [
      [
        "(?=(cat))",
        "kitten",
        "a cat tail :heart:",
        `<p>a ${"\u25a0".repeat(3)} tail <img `,
      ],
      [
        "(?<=(cat))",
        "m",
        "a cat tail :heart:",
        `<p>a ${"\u25a0".repeat(3)} tail <img `,
      ],
      ["a (?=(cat))", "x", "a cat :heart:", `<p>a ${"\u25a0".repeat(3)} <img `],
      [
        "(?<=(cat)) b",
        "x",
        "a cat b :heart:",
        `<p>a ${"\u25a0".repeat(3)} b <img `,
      ],
      [
        "q|(?=(cat) *)",
        "x",
        "a cat :heart:",
        `<p>a ${"\u25a0".repeat(3)} <img `,
      ],
      ["(?=(cat))", ":star:", "a cat", `<p>a ${"\u25a0".repeat(3)}</p>`],
      ["(?<=(cat))", ":star:", "a cat", `<p>a ${"\u25a0".repeat(3)}</p>`],
      [
        "(?=c(a?)at)",
        "X",
        "a cat tail :heart:",
        `<p>a ${"\u25a0".repeat(3)} tail <img `,
      ],
      [
        "(?=c()at)",
        "X",
        "a cat tail :heart:",
        `<p>a ${"\u25a0".repeat(3)} tail <img `,
      ],
      [
        "(?=()cat)",
        "X",
        "a cat tail :heart:",
        `<p>a X${"\u25a0".repeat(3)} tail <img `,
      ],
      [
        "(?<=cat)()",
        "X",
        "a cat tail :heart:",
        `<p>a ${"\u25a0".repeat(3)}X tail <img `,
      ],
      [
        "(?<=(dog) cat)",
        "X",
        "a dog cat tail :heart:",
        `<p>a X ${"\u25a0".repeat(3)} tail <img `,
      ],
      [
        "(?<=(dog) cat )",
        "X",
        "a dog cat tail :heart:",
        `<p>a X ${"\u25a0".repeat(3)} tail <img `,
      ],
    ]) {
      const censoredCaptureEngine = build(
        deepMerge({}, rawOpts, {
          siteSettings: { watched_words_regular_expressions: true },
          censoredRegexp: [{ "(cat)": { case_sensitive: true } }],
          watchedWordsReplace: {
            [pattern]: {
              word: pattern,
              replacement,
              case_sensitive: true,
            },
          },
        })
      );
      const cooked = censoredCaptureEngine.cook(input);
      assert.true(
        cooked.startsWith(expectedStart),
        `expected ${pattern} => ${replacement} on ${input} to preserve censorship, got ${cooked}`
      );
    }

    const htmlAndSingleEngine = build(
      deepMerge({}, rawOpts, {
        watchedWordsReplace: {
          "(?:(?<![\\p{L}\\p{M}\\p{N}\\p{Pc}]))(go go)(?:(?![\\p{L}\\p{M}\\p{N}\\p{Pc}]))":
            {
              word: "go go",
              replacement: "go",
              case_sensitive: false,
            },
          "(?:(?<![\\p{L}\\p{M}\\p{N}\\p{Pc}]))(name)(?:(?![\\p{L}\\p{M}\\p{N}\\p{Pc}]))":
            {
              word: "name",
              replacement: "<b>OK</b>",
              case_sensitive: false,
              html: true,
            },
          "(?:(?<![\\p{L}\\p{M}\\p{N}\\p{Pc}]))(at)(?:(?![\\p{L}\\p{M}\\p{N}\\p{Pc}]))":
            {
              word: "at",
              replacement: ":star:",
              case_sensitive: false,
            },
        },
      })
    );
    assert.true(
      htmlAndSingleEngine
        .cook("go go go go :heart:")
        .startsWith("<p>go go <img ")
    );
    assert.true(
      htmlAndSingleEngine
        .cook("{name} :heart:")
        .startsWith("<p>{<b>OK</b>} <img ")
    );
    assert.strictEqual(
      htmlAndSingleEngine.cook("[cat at](https://example.org)"),
      '<p><a href="https://example.org">cat at</a></p>'
    );
  });

  test("watched words replace with bad regex", function (assert) {
    const opts = {
      siteSettings: { watched_words_regular_expressions: true },
      watchedWordsReplace: {
        "(\\bu?\\b)": {
          word: "(\\bu?\\b)",
          replacement: "you",
          case_sensitive: false,
        },
      },
    };

    assert.cookedOptions(
      "one",
      opts,
      `<p>youoneyou</p>`,
      "does not loop infinitely"
    );
  });

  test("highlighted aliased languages", function (assert) {
    // "js" is an alias of "javascript"
    assert.cooked(
      "```js\nvar foo ='foo';\nvar bar = 'bar';\n```",
      `<pre data-code-wrap="js"><code class=\"lang-js\">var foo ='foo';
var bar = 'bar';
</code></pre>`,
      "code block with js alias works"
    );

    // "html" is an alias of "xml"
    assert.cooked(
      "```html\n<strong>fun</strong> times\n```",
      `<pre data-code-wrap="html"><code class=\"lang-html\">&lt;strong&gt;fun&lt;/strong&gt; times
</code></pre>`,
      "code block with html alias work"
    );
  });

  test("image grid", function (assert) {
    assert.cooked(
      "[grid]\n![](http://folksy.com/images/folksy-colour.png)\n[/grid]",
      `<div class="d-image-grid">
<p><img src="http://folksy.com/images/folksy-colour.png" alt role="presentation"></p>
</div>`,
      "image grid works"
    );

    assert.cooked(
      `[grid]
![](http://folksy.com/images/folksy-colour.png)
![](http://folksy.com/images/folksy-colour2.png)
![](http://folksy.com/images/folksy-colour3.png)
[/grid]`,
      `<div class="d-image-grid">
<p><img src="http://folksy.com/images/folksy-colour.png" alt role="presentation"><br>
<img src="http://folksy.com/images/folksy-colour2.png" alt role="presentation"><br>
<img src="http://folksy.com/images/folksy-colour3.png" alt role="presentation"></p>
</div>`,
      "image grid with 3 images works"
    );

    assert.cooked(
      `[grid]
![](http://folksy.com/images/folksy-colour.png) ![](http://folksy.com/images/folksy-colour2.png)
![](http://folksy.com/images/folksy-colour3.png)
[/grid]`,
      `<div class="d-image-grid">
<p><img src="http://folksy.com/images/folksy-colour.png" alt role="presentation"> <img src="http://folksy.com/images/folksy-colour2.png" alt role="presentation"><br>
<img src="http://folksy.com/images/folksy-colour3.png" alt role="presentation"></p>
</div>`,
      "image grid with mixed block and inline images works"
    );

    assert.cooked(
      "[grid]![](http://folksy.com/images/folksy-colour.png) ![](http://folksy.com/images/folksy-colour2.png)[/grid]",
      `<div class="d-image-grid">
<p><img src="http://folksy.com/images/folksy-colour.png" alt role="presentation"> <img src="http://folksy.com/images/folksy-colour2.png" alt role="presentation"></p>
</div>`,
      "image grid with inline images works"
    );
  });
});
