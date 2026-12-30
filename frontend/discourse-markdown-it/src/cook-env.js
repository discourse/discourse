import deprecated from "discourse/lib/deprecated";

const POST_OPTIONS = [
  "topicId",
  "postId",
  "userId",
  "hashtagUserIds",
  "forceQuoteLink",
];

let currentEnv;

/**
 * Builds the markdown-it `env` for one cook. Rules read the details of the post
 * from `state.env.discourse`.
 *
 * @param {Object} [postOptions]
 * @param {number} [postOptions.topicId]
 * @param {number} [postOptions.postId]
 * @param {number} [postOptions.userId]
 * @param {number[]} [postOptions.hashtagUserIds]
 * @param {boolean} [postOptions.forceQuoteLink]
 */
export function buildEnv(postOptions) {
  const discourse = { hashtagLookupCaches: new Map(), hoisted: {} };

  for (const name of POST_OPTIONS) {
    discourse[name] = postOptions?.[name];
  }

  return { discourse };
}

export function getCurrentEnv() {
  return currentEnv ?? buildEnv();
}

export function withEnv(env, callback) {
  const previousEnv = currentEnv;
  currentEnv = env;

  try {
    return callback();
  } finally {
    currentEnv = previousEnv;
  }
}

/**
 * Lets older plugins and themes read the details of the post from the engine's
 * options. They are undefined during setup, because an engine cooks many posts.
 */
export function addDeprecatedPostOptions(options) {
  POST_OPTIONS.forEach((name) => {
    Object.defineProperty(options, name, {
      configurable: true,
      get() {
        deprecated(
          `The markdown-it option \`${name}\` is deprecated. Use \`state.env.discourse.${name}\` in a rule, or \`env.discourse.${name}\` in a renderer. It is undefined during setup.`,
          {
            id: "discourse.markdown-it.post-options",
            since: "2027.1.0-latest",
          }
        );
        return currentEnv?.discourse[name];
      },
    });
  });
}
