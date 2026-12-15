# Discourse Events

Adds the ability to create a dynamic calendar in the first post of a topic.

Topic discussing the plugin itself can be found here: [https://meta.discourse.org/t/discourse-calendar/97376](https://meta.discourse.org/t/discourse-calendar/97376)

## Event registration forms

Admins manage reusable forms under **Admin → Plugins → Events → Registration forms**. Members in **Groups that can create events** can also create forms and manage their own. In the event editor, **Create new** opens the form editor in a new tab. Saving the form selects it in the event draft. Published events keep the questions selected at publication.

RSVP-enabled events default to **No registration form**. When a host selects a form, members complete it when they RSVP as Going. **Notify hosts when someone registers** is on by default and can be turned off in advanced mode. Submissions received while notifications are off appear on the Submissions page and in the CSV export only. Without a form, turning notifications on records each signed-in member’s details when they RSVP as Going.

**Admin → Plugins → Events → Submissions** shows registration counts and the latest submission time by event. When notifications are on, the first registration starts a personal message to the event hosts. Its first post summarizes how many members registered or withdrew, and each registration is a reply with the member’s answers. When a member stops going, their reply is marked as withdrawn and a note is added to the thread. Hosts can export a CSV from the event menu. Account email addresses are included only in exports requested by an administrator who also hosts the event.

Signed-in members see their primary account email in a disabled field when they register. Form previews show the viewer’s own address.

When a bulk invitation specifies Going for an event with registration enabled, new invitees receive an invitation to register. Existing attendees keep their response and recurrence choice. Withdrawing from a later occurrence preserves earlier one-time RSVPs. Hosts who can see the event can still export its submissions after removing the form.

To keep submissions available for export, staff can’t move an event post or merge its topic into another discussion while it has registration submissions, including withdrawn ones. Staff can still move replies separately.

With **Create a new topic for each occurrence** enabled, a recurring registration follows the member’s Going RSVP into each new topic. If the member picked a future date, their submission keeps that date until the series reaches it. Hosts can export the answers from the selected occurrence and later occurrences without receiving a new registration message each time. Withdrawing leaves completed occurrences unchanged.

## Customization

### Events

- `discourse_post_event_event_will_start` this DiscourseEvent will be triggered one hour before an event starts
- `discourse_post_event_event_started` this DiscourseEvent will be triggered when an event starts
- `discourse_post_event_event_ended` this DiscourseEvent will be triggered when an event ends

### Custom Fields

Custom fields can be set in plugin settings. Once added a new form will appear on event UI.
These custom fields are available when a plugin event is triggered.

### Holidays

See an incorrect or missing holiday? Familiarize yourself with the [holiday definition Syntax](vendor/holidays/definitions/doc/SYNTAX.md). Then make your updates in the `vendor/holiday/definitions` directory.

Generate updated holidays as follows.

```sh
cd vendor/holidays

# Generate holiday definitions
rake generate:definitions
```

Install the plugin and switch to the discourse root(not the plugin directory).

```sh
# Collect all holiday regions into assets/javascripts/lib/regions.js
bin/rails javascript:update_constants
```

### Interactions with Other Plugins

You can use an element of this plugin with the [Right Sidebar Blocks](https://github.com/discourse/discourse-right-sidebar-blocks) component. You'll want to ensure the desired route is enabled via the `events calendar categories` setting. In Right Sidebar Block's settings, the block name will be `upcoming-events-list`, and the params use this [syntax](https://momentjs.com/docs/#/displaying/format/), for example `MMMM D, YYYY`.
