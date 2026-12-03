export const VIDEO_LINK_QUERY_PARAMS = ["t", "v"];

const SECONDS = /^\d+(\.\d+)?$/;
const POSITION = /^[1-9]\d*$/;

/**
 * Reads what a link to a post asks of the post's videos: `t` is where to start, in
 * seconds, and `v` picks a video other than the first by its position in the post.
 *
 * @param {number} topicId
 * @param {number} postNumber
 * @param {URLSearchParams|Object} [params]
 * @returns {{ topicId: number, postNumber: number, video: number, seconds: number }|null}
 */
export function videoLinkFromParams(topicId, postNumber, params) {
  const { t, v = "1" } =
    params instanceof URLSearchParams
      ? Object.fromEntries(params)
      : (params ?? {});

  if (!SECONDS.test(t) || !POSITION.test(v)) {
    return null;
  }

  return { topicId, postNumber, video: Number(v), seconds: Number(t) };
}

/**
 * Whether a link asks for the video shown at a place in a post.
 *
 * @param {{ topicId: number, postNumber: number, video: number }} place
 * @param {{ topicId: number, postNumber: number, video: number }|null} link
 * @returns {boolean}
 */
export function linksToVideoAt(place, link) {
  return Boolean(
    place &&
    link &&
    place.topicId === link.topicId &&
    place.postNumber === link.postNumber &&
    place.video === link.video
  );
}

/**
 * The id of the element that shows a video in a post.
 *
 * @param {{ postNumber: number, video: number }} place
 * @returns {string}
 */
export function videoAnchor({ postNumber, video }) {
  return `post-${postNumber}-video-${video}`;
}

/**
 * The anchor a link leads to inside a post, when it is the post the link names and it
 * shows videos.
 *
 * @param {{ post_number: number, video_assets?: Object[] }|null|undefined} post
 * @param {{ postNumber: number, video: number }|null} link
 * @returns {string|undefined}
 */
export function linkedVideoAnchor(post, link) {
  if (
    link &&
    post?.post_number === link.postNumber &&
    post.video_assets?.length
  ) {
    return videoAnchor(link);
  }
}

/**
 * Makes the address of a post lead to a time in one of its videos.
 *
 * @param {string} postUrl
 * @param {number} seconds
 * @param {number} [video] The video's position in the post, counted from 1.
 * @returns {string}
 */
export function videoLinkUrl(postUrl, seconds, video = 1) {
  const url = new URL(postUrl, window.location.origin);
  url.searchParams.set("t", seconds);
  if (video > 1) {
    url.searchParams.set("v", video);
  }
  return url.toString();
}
