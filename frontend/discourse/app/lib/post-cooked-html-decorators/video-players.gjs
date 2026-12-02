import DiscourseVideoPlayer from "discourse/components/discourse-video-player";

const CookedVideoPlayer = <template>
  <DiscourseVideoPlayer
    @asset={{@data.asset}}
    @fallbackUrl={{@data.fallbackUrl}}
    @posterUrl={{@data.posterUrl}}
  />
</template>;

function matchAssetForContainer(container, videoAssets) {
  if (!videoAssets?.length) {
    return null;
  }

  const token = container.dataset.videoToken;
  if (token) {
    const byToken = videoAssets.find((a) => a.token === token);
    if (byToken) {
      return byToken;
    }
  }

  const origSrc = container.dataset.origSrc || "";
  if (origSrc) {
    const byShortUrl = videoAssets.find(
      (a) => a.upload_short_url && a.upload_short_url === origSrc
    );
    if (byShortUrl) {
      return byShortUrl;
    }
  }

  const videoSrc = container.dataset.videoSrc || "";
  if (videoSrc) {
    const bySha = videoAssets.find(
      (a) => a.upload_sha1 && videoSrc.includes(a.upload_sha1)
    );
    if (bySha) {
      return bySha;
    }
  }

  return videoAssets.length === 1 ? videoAssets[0] : null;
}

export default function decorateVideoPlayers(element, context) {
  const { post, helper } = context;
  const videoAssets = post?.video_assets;
  if (!videoAssets?.length || !helper?.renderGlimmer) {
    return;
  }

  const containers = element.querySelectorAll(".video-placeholder-container");
  containers.forEach((container) => {
    const asset = matchAssetForContainer(container, videoAssets);
    if (!asset) {
      return;
    }

    container.dataset.videoPlayerHydrated = "true";
    container.classList.add("discourse-video-player-host");
    container.innerHTML = "";

    helper.renderGlimmer(container, CookedVideoPlayer, {
      asset,
      fallbackUrl: container.dataset.videoSrc || null,
      posterUrl: container.dataset.thumbnailSrc || null,
    });
  });
}
