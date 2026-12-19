/**
 * The path of a user's admin page, without the subfolder.
 *
 * @param id - The user's id.
 * @param username - The username as it appears in the path; callers decide
 *   its case and encoding.
 */
export default function adminUserPath(
  id: number | string,
  username: string
): string {
  return `/admin/users/${id}/${username}`;
}
