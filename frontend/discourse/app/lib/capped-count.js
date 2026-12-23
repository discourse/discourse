const MAX_DISPLAYED_COUNT = 99;

export default function cappedCount(count) {
  return count > MAX_DISPLAYED_COUNT ? `${MAX_DISPLAYED_COUNT}+` : count;
}
