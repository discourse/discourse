const registeredLinkTypes = [];

export function registerMemberOnboardingLinkType(linkType) {
  registeredLinkTypes.push(linkType);
}

export function memberOnboardingLinkTypes() {
  return registeredLinkTypes;
}

export function resetMemberOnboardingLinkTypes() {
  registeredLinkTypes.length = 0;
}
