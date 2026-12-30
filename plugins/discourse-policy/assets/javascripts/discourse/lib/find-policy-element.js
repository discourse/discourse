const EMBEDDED_CONTENT = "blockquote, .onebox, .chat-transcript";

export default function findPolicyElement(cooked) {
  return [...cooked.querySelectorAll("div.policy")].find(
    (element) => !element.closest(EMBEDDED_CONTENT)
  );
}
