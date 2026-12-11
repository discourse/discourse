---
title: Managing staff roles for bots
short_title: Bot staff roles
---

A human administrator can grant eligible bots admin and moderator access independently from the bot's admin page or from Setup for a connected external agent. An existing connection remains available when its staff roles are managed through this feature. Moderation takes effect immediately. Admin access requires two-factor authentication when available, or email confirmation otherwise. Choose a duration, a specific end time, or no expiry. Preset durations start when access is granted, not when confirmation is requested.

Use the least privileged role and API key scopes that work for the integration. Staff bots can access restricted staff content and are exempt from some rate limits and review checks. Admin bots can also change site settings, access restricted categories and personal messages, and create API keys. Untrusted content can trick an automated bot into taking actions with those privileges.

An admin bot is a full administrator. Discourse deliberately applies the same admin permissions to bots as to people, without bot-specific exceptions, so only grant admin to a bot you would trust as a full administrator. Expiry stops access you forget to revoke; it does not contain a bot that misuses its role. Until the role ends, an admin bot can make changes that outlast it, such as granting staff roles, creating API keys, changing authentication settings, or restoring a backup.

A role ends at its deadline for new requests. Work already under way, such as queued jobs, topic timers, or open connections, can still act with the role for up to about five minutes until expiry completes.

Only this feature manages staff roles on bots. A bot that becomes staff another way, for example by redeeming a staff invite link, cannot be managed here; remove that role from the Rails console.

Creating or restoring a revoked API key for all users or for an administrator requires the administrator performing the action to verify with an enrolled second factor, if one is available. This applies to all scope modes and to new keys generated for an already connected bot with admin access. If verification is required, sign in to the admin interface in a browser; an API key alone cannot authorize the action. A new key is shown once. Keys created on the API keys page expire after six months unless you choose another date or no expiry; the expiry cannot be changed later. Keys generated while creating a bot or setting up an external agent do not expire. Restoring a revoked key does not show its secret or extend its expiry.

Expiry removes the role and associated automatic group memberships. It does **not** revoke keys the bot created while it was an admin. Expiry and manual revocation record a count and a limited list of those keys in the staff action log. Review and revoke keys separately as needed. Losing the last staff role can also remove staff flair or group settings and reset the site's contact username.

If you restore a backup taken before a role was revoked, the restored grant can be active again until its original expiry. Review bot roles and API keys after a restore.
