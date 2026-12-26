---
name: discourse-json-api-authoring
description: Use when implementing or reviewing versioned JSON:API endpoints in Discourse core or plugins with JsonApiKit. Covers resource declarations, Guardian visibility, controller actions, collection queries, relationships and request specs. Legacy Rails JSON endpoints and frontend WarpDrive models follow separate conventions.
---

# Authoring Discourse JSON:API endpoints

Work at the application boundary. Read the JSON:API Kit section of `AGENTS.md` and check the matching paths in `CODEOWNERS` before editing. Existing Kit APIs are available to endpoint authors. Changes to the Kit itself, including its shared test helpers and version-change infrastructure, require the listed owner's request or explicit approval. If the Kit cannot express a requirement, describe the gap and its effect and ask the engineer to coordinate with `@discourse/dev-xp`. Keep independent application work moving.

## Trace an existing endpoint

Paths below are relative to the Discourse root.

- For a core read, follow `namespace :api` in `config/routes.rb`, `app/controllers/api/groups_controller.rb`, `app/resources/group_resource.rb` and `spec/requests/api/groups_controller_spec.rb`. The similarly named `groups_spec.rb` covers a different API.
- For a plugin collection or write, start in `plugins/discourse-data-explorer/`. Compare `config/routes.rb`, `app/controllers/discourse_data_explorer/queries_controller.rb`, `app/resources/discourse_data_explorer/query_resource.rb` and `spec/requests/api/queries_spec.rb`. The singular query controller handles legacy routes.
- Find other consumers of the resource before changing it. Search for both the class and declarations such as `has_many :groups`. A different controller can include the same resource under a different permission check.

## Choose the smallest contract

Identify the callers, allowed records and fields, response type, and behavior for denied and missing records. Compare with the existing Guardian checks and application services for that operation.

- Inherit from `JsonApiKit::BaseController`, declare `resource :groups` or the appropriate plural name, and expose only the requested routes. The Kit supplies `index` and `show` through `app/controllers/json_api_kit/base_controller/fetching.rb`. Preserve endpoint guards and plugin enablement checks.
- The Active Record adapter defaults to `resource.model.all`. For viewer-specific access, declare a `scope` block receiving the guardian and returning an authorized relation. Apply visibility before filtering and pagination. Check both collection and individual reads, including related resources.
- Declare only intended attributes. A computed attribute receives the record. A `readable:` predicate can restrict field exposure. Check the wire representation with sparse fieldsets and includes, especially for computed fields and private data. Preload associations used across a page.
- For writes, expose intended inputs with `writable: true` and appropriate types. Keep action authorization and validation in the application. Follow the plugin's use of `service_params`, `render_document` and `render_validation_errors`. The Kit parses the request body itself. A transition such as restore uses `transition_action`. Check the resulting state and error document.

## Collections and relationships

For example, to expose an admin-only group collection alongside the existing member read, preserve `ensure_admin` and extend the existing route in the API namespace.

```ruby
resources :groups, only: %i[index show]
```

If the contract calls for exact name filtering and optional name ordering, the Active Record resource can declare

```ruby
filter :name
sort :name
```

The default filter uses a column equality condition for a scalar. For substring search, use an explicit filter block on the supplied relation, escape LIKE metacharacters and bind the value. Data Explorer's `filter :search` shows the pattern.

- Declare allowed sorts before referencing them in `default_sort`. Keep existing defaults unless the contract requires a change. In particular, Data Explorer tests embedded groups in ID order with a default page size of 25. A shared resource change can alter that behavior.
- Use `page` to override limits when needed. Follow the Kit's cursor links for `page[after]` and `page[before]`. The `anchor` declaration supports positioning around a value and is optional for ordinary cursor traversal.
- Use `has_one` and `has_many` for relationships. Distinguish identifiers at `.../relationships/groups`, full records at `.../groups`, and compound documents using `include=groups`. See the plugin's `QueryRelationshipsController` and `QueryRelatedResourcesController`. Verify each exposed path respects parent visibility and membership.

## Verify the wire contract

Use `.skills/discourse-writing-rspec-tests`. For these versioned routes, use the extensionless path shown in the JSON:API specs. In a request spec send `"HTTP_API_VERSION" => JsonApiKit::Timeline.current.to_s`. A client pins a supported date using `Api-Version`. Use `application/vnd.api+json` for JSON:API bodies and request it with `Accept`. Check earlier supported versions when changing existing behavior.

- Check type, string IDs, camelCase attribute keys and omitted fields. Cover a permitted user and a denied user, and exercise scoped or missing records where relevant.
- When a request spec follows absolute links, set `host! Discourse.current_hostname` before `sign_in` so the session stays on the same host. Filter to known records, request a small page, and follow the returned `links.next` with the same headers. Compare the combined IDs in order and check the final link. Include tied sort values where allowed. Exercise invalid filters or sorts and the empty collection.
- Resource specs with `type: :resource` can use `expose`, `have_many`, `sort_on`, `filter_on`, `anchor_on` and `paginate`. See `plugins/discourse-data-explorer/spec/resources/discourse_data_explorer/query_resource_spec.rb`. Pair declarations with observable request behavior.
- For the groups example, run the core specs and the plugin regression with Data Explorer available.

```sh
bin/rspec spec/resources/group_resource_spec.rb spec/requests/api/groups_controller_spec.rb
bin/rspec plugins/discourse-data-explorer/spec/requests/api/query_relationships_spec.rb
```
