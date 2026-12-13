export function placementToAttribute(placement) {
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
  { tracks, contentPlacement },
  defaults
) {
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
    tracks,
    contentPlacement: contentPlacement || (centered ? "center" : tracks),
  };
}

export function validateTracksPlacement(tracks, placement = null) {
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
