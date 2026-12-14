import DiscourseVideoPlayer from "discourse/components/discourse-video-player";
import { videoAnchor, videoLinkUrl } from "discourse/lib/video-link";

const CookedVideoPlayer = <template>
  <DiscourseVideoPlayer
    @asset={{@data.asset}}
    @fallbackUrl={{@data.fallbackUrl}}
    @onAssetUpdate={{@data.onAssetUpdate}}
    @placeInPost={{@data.placeInPost}}
    @posterUrl={{@data.posterUrl}}
    @timestampUrl={{@data.timestampUrl}}
  />
</template>;

function safeMediaUrl(url) {
  if (!url) {
    return null;
  }
  if (url.startsWith("/") && !url.startsWith("//")) {
    return url;
  }
  try {
    const parsed = new URL(url, window.location.origin);
    if (parsed.protocol === "http:" || parsed.protocol === "https:") {
      return parsed.href;
    }
  } catch {
    return null;
  }
  return null;
}

function matchAssetForContainer(container, videoAssets) {
  if (!videoAssets?.length) {
    return null;
  }

  const videoSrc = safeMediaUrl(container.dataset.videoSrc);
  if (!videoSrc) {
    return null;
  }

  // A video its provider hosts has no file of its own, so it is cooked with its short path.
  return (
    videoAssets.find(
      (asset) =>
        (asset.upload_sha1 && videoSrc.includes(asset.upload_sha1)) ||
        (asset.upload_short_path && videoSrc.endsWith(asset.upload_short_path))
    ) ?? null
  );
}

export default function decorateVideoPlayers(element, context) {
  const { post, helper } = context;
  const videoAssets = post?.video_assets;
  if (!videoAssets?.length || !helper?.renderGlimmer) {
    return;
  }

  const containers = element.querySelectorAll(".video-placeholder-container");
  containers.forEach((container, index) => {
    const asset = matchAssetForContainer(container, videoAssets);
    if (!asset) {
      return;
    }

    // Counted among every video of the post, so that a link keeps leading to the same one
    // whichever of them have a player.
    const placeInPost = {
      topicId: post.topic_id,
      postNumber: post.post_number,
      video: index + 1,
    };

    container.id = videoAnchor(placeInPost);
    container.dataset.videoPlayerHydrated = "true";
    container.classList.add("discourse-video-player-host");
    container.innerHTML = "";

    helper.renderGlimmer(container, CookedVideoPlayer, {
      asset,
      fallbackUrl: safeMediaUrl(container.dataset.videoSrc),
      // A post is rendered again from its own data after scrolling out of view, so the
      // progress a player heard about has to be kept there.
      onAssetUpdate: (update) => Object.assign(asset, update),
      placeInPost,
      posterUrl: safeMediaUrl(container.dataset.thumbnailSrc),
      timestampUrl: (seconds) =>
        videoLinkUrl(post.shareUrl, seconds, placeInPost.video),
    });
  });
}
