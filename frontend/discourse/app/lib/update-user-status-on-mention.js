import { UserStatusMessage } from "discourse/lib/user-status-message";

const userStatusMessages = new WeakMap();
const mentionRefs = new WeakMap();
const trackedMentions = new Set();
const mentionRegistry = new FinalizationRegistry((ref) => {
  trackedMentions.delete(ref);
});

export function updateUserStatusOnMention(owner, mention, status) {
  removeStatus(mention);
  if (status) {
    const userStatusMessage = new UserStatusMessage(owner, status);
    const ref = new WeakRef(mention);
    userStatusMessages.set(mention, userStatusMessage);
    mentionRefs.set(mention, ref);
    trackedMentions.add(ref);
    mentionRegistry.register(mention, ref, ref);
    mention.appendChild(userStatusMessage.html);
  }
}

export function destroyUserStatusOnMentions(container) {
  if (container) {
    container.querySelectorAll("a.mention").forEach((mention) => {
      destroyStatus(mention);
    });
    return;
  }

  for (const ref of [...trackedMentions]) {
    const mention = ref.deref();
    if (mention) {
      destroyStatus(mention);
    } else {
      trackedMentions.delete(ref);
    }
  }
}

function destroyStatus(mention) {
  const instance = userStatusMessages.get(mention);
  if (instance) {
    instance.destroy();
    userStatusMessages.delete(mention);
  }

  const ref = mentionRefs.get(mention);
  if (ref) {
    trackedMentions.delete(ref);
    mentionRegistry.unregister(ref);
    mentionRefs.delete(mention);
  }
}

function removeStatus(mention) {
  destroyStatus(mention);
  mention.querySelector("span.user-status-message")?.remove();
}
