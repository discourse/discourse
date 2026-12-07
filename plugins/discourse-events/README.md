# Discourse Events

Adds the ability to create a dynamic calendar in the first post of a topic.

Topic discussing the plugin itself can be found here: [https://meta.discourse.org/t/discourse-calendar/97376](https://meta.discourse.org/t/discourse-calendar/97376)

## Attendance at recurring events

Each series shares a topic. Participants can choose an upcoming date to RSVP, see who is attending, or copy a link to that meeting. A participant who selects “This event and all following events” can respond differently to any one date.

`DiscourseEvents::Events::Invitee` holds the current attendance status and the recurring preference. An `OccurrenceResponse` stores a participant’s answer for one meeting. That answer takes precedence over the recurring preference. When the series advances, the new current status reflects that meeting’s response.

Changing the time on the same meeting day preserves individual answers, shared links, and calendar feed identifiers. When the organizer changes the recurrence, dates that still occur keep their identity. A date removed and later added again is a new meeting with its own links and answers. Timed meetings use the event’s local day. All-day meetings use their calendar date. Removing the event block retires its occurrence links. Recreating the event in the same post gives it new occurrence links and calendar feed identifiers. The topic URL continues to open the post.

When a recurring meeting ends, its final RSVPs are saved before the series advances. Its link then shows a read-only participant list, including people who later leave the series. Earlier meetings without a recorded list show the date only. Converting the series to a single event makes the personal calendar and its feed show only the standalone event.

The event’s attendee limit applies independently to each meeting. The card shows individual empty seats for capacities up to five. Larger events show the number of places available and up to five participant avatars. Opening the participant list loads 50 people at a time. The calendar menu can export the selected date or the whole series.

## Customization

Connectors that replace `discourse-post-event-info` can render its `Dates`, `Invitees` and `Status` components for the displayed meeting. When `outletArgs.usesOccurrences` is true, use `outletArgs.occurrence.occurrence_key` to identify the meeting, `starts_at` for its scheduled time, and `status` for the participant’s answer. The occurrence is unavailable while dates load. Keep actions and attendance-dependent content hidden during that interval. The `event` argument continues to describe the series.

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
