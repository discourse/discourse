import type { Placement, Track, Tracks } from "./types.ts";

interface Layout {
  tracks: Track;
  contentPlacement: Placement;
}

export function placementToAttribute(placement: Placement) {
  switch (placement) {
    case "top":
      return "start";
    case "left":
    case "right":
    case "center":
      return placement;
    default:
      return "end";
  }
}

export function resolveTracksAndPlacement(
  {
    tracks,
    contentPlacement,
  }: { tracks?: Tracks | null; contentPlacement?: Placement | null },
  defaults: Layout
): Layout {
  validateTracksPlacement(tracks, contentPlacement);

  if (!tracks) {
    if (!contentPlacement) {
      return {
        tracks: defaults.tracks,
        contentPlacement: defaults.contentPlacement,
      };
    }

    return {
      tracks: contentPlacement === "center" ? "bottom" : contentPlacement,
      contentPlacement,
    };
  }

  if (Array.isArray(tracks)) {
    tracks = tracks.includes("left") ? "horizontal" : "vertical";
  }

  const centered = tracks === "horizontal" || tracks === "vertical";
  return {
    tracks: tracks as Track,
    contentPlacement:
      contentPlacement || (centered ? "center" : (tracks as Placement)),
  };
}

export function validateTracksPlacement(
  tracks?: Tracks | null,
  placement: Placement | null = null
) {
  const hasMismatchedEdge = ["top", "bottom", "left", "right"].some(
    (edge) => placement?.includes(edge) && tracks && tracks !== edge
  );
  const hasBidirectionalTracks =
    !placement?.includes("center") &&
    tracks &&
    ((tracks.includes("top") && tracks.includes("bottom")) ||
      (tracks.includes("left") && tracks.includes("right")));

  if (hasMismatchedEdge || hasBidirectionalTracks) {
    throw new Error(
      `'placement' prop value '${placement}' cannot be used with 'tracks' prop value '${tracks}'.`
    );
  }

  return true;
}
