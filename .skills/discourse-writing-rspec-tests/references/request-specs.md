# Request Specs

Discourse uses **request specs** (`spec/requests/`) rather than controller specs to test controllers. They drive real HTTP requests against the Rails router, so they verify routing, middleware, controller actions, and response payloads end-to-end.

## File and Top-Level Naming

The `Discourse/RequestSpecStructure` cop enforces these rules:

- **File**: mirror the controller's path. `app/controllers/admin/groups_controller.rb` is tested in `spec/requests/admin/groups_controller_spec.rb`.
- **Top-level**: one `RSpec.describe` per file, with the full controller constant (e.g. `RSpec.describe Admin::GroupsController do`), not a string.
- **Everything else goes elsewhere**: specs that span controllers, or test middleware, plugin hooks or controller class methods, belong in `spec/integration`, and API documentation specs belong in `spec/api`.

```rb
# frozen_string_literal: true

RSpec.describe BookmarksController do
  fab!(:user)

  describe "#create" do
    # ...
  end
end
```

## Group by Controller Action

**One `describe` block per controller action**, named `"#action_name"`. Every group directly inside the controller's block must be an action:

```rb
describe "#index" do
end

describe "#create" do
end

describe "#destroy" do
end
```

The `#` prefix identifies an instance method. Each action's describe block is the home for all scenarios that hit that action — signed-in vs anonymous, permission variations, parameter variations, etc.

## Scenarios Within an Action

Use `context` blocks for scenarios within an action — pair positive and negative cases:

```rb
describe "#create" do
  before { sign_in(user) }

  it "creates the bookmark" do
    post "/bookmarks.json", params: { bookmarkable_id: post.id, bookmarkable_type: "Post" }
    expect(response.status).to eq(200)
  end

  context "when the user has reached the bookmark limit" do
    before { SiteSetting.max_bookmarks_per_user = 1 }

    it "returns a 400 with an explanatory error" do
      # ...
    end
  end
end
```

Keep nesting to 2 levels max (per the top-level testing principles). If a scenario needs more depth, flatten by encoding it into the `it` description.

## Authentication

Sign in inside the action's `describe` block (or a `context`), not at the top of the file — different actions often have different auth requirements:

```rb
describe "#create" do
  before { sign_in(user) }
  # ...
end
```

For anonymous-user scenarios, omit `sign_in` and assert the expected redirect or 403.

## What to Assert

Request specs verify the **observable HTTP behavior** and any externally visible side effects:

- **Response status**: `expect(response.status).to eq(200)`
- **Response body**: `expect(response.parsed_body["errors"]).to include(...)` — use `parsed_body` for JSON
- **Persisted state**: `expect(Bookmark.find_by(id: bookmark.id)).to eq(nil)` — direct DB checks are fine here, since the controller's job is to mutate state
- **Emitted events / enqueued jobs** when relevant

**Don't** assert on internal method calls (`Controller.any_instance.expects(:foo)`) — that couples the test to implementation. If the response and state are correct, the implementation is correct.

## Issuing Requests

Make real HTTP calls — don't stub the controller:

```rb
get "/bookmarks.json"
post "/bookmarks.json", params: { ... }
put "/bookmarks/#{id}.json", params: { ... }
delete "/bookmarks/#{id}.json"
```

Use the `.json` suffix for JSON endpoints; omit it for HTML endpoints.
