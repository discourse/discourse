let _chatChannelNavbarActions = [];

export function registerChatChannelNavbarAction(navbarAction) {
  if (!navbarAction.id) {
    throw new Error(
      "Attempted to register a chat channel navbar action with no id."
    );
  }

  if (!navbarAction.icon || !navbarAction.label) {
    throw new Error(
      `Attempted to register a chat channel navbar action: ${navbarAction.id} with no icon or label.`
    );
  }

  if (typeof navbarAction.action !== "function") {
    throw new Error(
      `Attempted to register a chat channel navbar action: ${navbarAction.id} with no action.`
    );
  }

  if (_chatChannelNavbarActions.some(({ id }) => id === navbarAction.id)) {
    return;
  }

  _chatChannelNavbarActions.push(navbarAction);
}

export function chatChannelNavbarActions() {
  return _chatChannelNavbarActions;
}

export function resetChatChannelNavbarActions() {
  _chatChannelNavbarActions = [];
}
