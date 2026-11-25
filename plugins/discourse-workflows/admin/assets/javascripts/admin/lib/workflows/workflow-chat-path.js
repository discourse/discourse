/**
 * The page where a member starts a chat with a workflow's chat trigger. With `draft`, it
 * tests the unpublished draft instead of the published workflow.
 *
 * @param {number|string} workflowId
 * @param {string} triggerNodeId
 * @param {Object} [options]
 * @param {boolean} [options.draft]
 * @returns {string}
 */
export default function workflowChatPath(
  workflowId,
  triggerNodeId,
  { draft = false } = {}
) {
  const path = `/workflows/chat/${workflowId}/${encodeURIComponent(triggerNodeId)}`;
  return draft ? `${path}?draft=true` : path;
}
