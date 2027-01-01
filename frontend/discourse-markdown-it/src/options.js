import { deepMerge } from "discourse/lib/object";

const PER_COOK_OPTION_KEYS = [
  "topicId",
  "postId",
  "userId",
  "hashtagUserIds",
  "forceQuoteLink",
  "hashtagTypesInPriorityOrder",
  "hashtagLookupLimit",
  "hashtagIcons",
];

export function rebindDiscourseOptions(discourse, cookOpts) {
  for (const key of PER_COOK_OPTION_KEYS) {
    discourse[key] = cookOpts[key];
  }
}

// the options are passed here and must be explicitly allowed with
// the const options & state below
export default function buildOptions(state) {
  const {
    siteSettings,
    getURL,
    lookupAvatar,
    lookupPrimaryUserGroup,
    getTopicInfo,
    topicId,
    postId,
    forceQuoteLink,
    userId,
    hashtagUserIds,
    getCurrentUser,
    currentUser,
    lookupAvatarByPostNumber,
    lookupPrimaryUserGroupByPostNumber,
    formatUsername,
    emojiUnicodeReplacer,
    lookupUploadUrls,
    previewing,
    censoredRegexp,
    disableEmojis,
    customEmojiTranslation,
    watchedWordsReplace,
    watchedWordsLink,
    emojiDenyList,
    featuresOverride,
    markdownItRules,
    additionalOptions,
    hashtagTypesInPriorityOrder,
    hashtagIcons,
    hashtagLookup,
    hashtagLookupLimit,
    allowedIframes,
  } = state;

  let features = {};

  if (state.features) {
    features = deepMerge(features, state.features);
  }

  const options = {
    sanitize: true,
    getURL,
    features,
    lookupAvatar,
    lookupPrimaryUserGroup,
    getTopicInfo,
    topicId,
    postId,
    forceQuoteLink,
    userId,
    hashtagUserIds,
    getCurrentUser,
    currentUser,
    lookupAvatarByPostNumber,
    lookupPrimaryUserGroupByPostNumber,
    formatUsername,
    unicodeUsernames: siteSettings.unicode_usernames,
    emojiUnicodeReplacer,
    lookupUploadUrls,
    censoredRegexp,
    customEmojiTranslation,
    allowedHrefSchemes: siteSettings.allowed_href_schemes
      ? siteSettings.allowed_href_schemes.split("|")
      : null,
    // Server-side `pretty_text.rb` passes the modifier-applied list as `allowedIframes`;
    // client-side composer preview falls back to deriving it from `siteSettings`.
    // Only allow urls with at least 3 slashes. Ex: 'https://example.com/'.
    allowedIframes: (
      allowedIframes ??
      siteSettings.allowed_iframes?.split("|") ??
      []
    ).filter((str) => (str.match(/\//g) || []).length >= 3),
    markdownIt: true,
    previewing,
    disableEmojis,
    watchedWordsReplace,
    watchedWordsLink,
    emojiDenyList,
    featuresOverride,
    markdownItRules,
    additionalOptions,
    hashtagTypesInPriorityOrder,
    hashtagIcons,
    hashtagLookup,
    hashtagLookupLimit,
  };

  return { options, siteSettings, state };
}
