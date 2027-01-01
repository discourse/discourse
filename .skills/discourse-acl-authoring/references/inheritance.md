# ACL inheritance

Including `AclTarget` gives a model its own ACL. A parent provider opts the model into inheritance by declaring the relationship and which roles pass from parent to child. `Acl::Inheritance.can_inherit_grants?` checks the child side of registered providers. `can_propagate_grants?` checks the parent side. `Site#access_control` publishes `acl_inheritance` and `acl_propagation` as arrays of `acl_target_key` values.

## Register a parent provider

- Return the Active Record classes from `child_model` and `parent_model`. They can be the same class.
- Return an Active Record relation from `parent_pairs`, with at most one row per child and columns aliased to `child_id` and `parent_id`. The shared lookup composes it into SQL for both individual checks and lists. If several providers cover the same child type, define their relationships so that each child gets at most one match across providers. The lookup skips ambiguous children.
- Define `PERMISSIONS` as a map from child role to parent role. Both sides use IDs from their models' `ACL_PERMISSIONS`. Use an entry such as `"post" => "join"` if a `join` grant on the parent should grant `post` on the child. A dedicated child channel can have that link. A shared channel keeps its own audience and stays out of that provider's relation.

Plugin ACL targets still need their usual [target registration](manager-and-plugin-integration.md#plugin-target-registration). Register the provider in the plugin that owns the relationship.

```ruby
after_initialize do
  DiscoursePluginRegistry.register_acl_parent_provider(MyPlugin::TargetParents, self)
end
```

### Category example

`Category` is an `AclTarget` with `ACL_PERMISSIONS = Acl::Permissions.new(:moderate, :manage_private_spaces)`. Both ends are categories, and the roles keep their names across the link.

```ruby
module Acl
  class CategoryParents
    PERMISSIONS = {
      Category::ACL_PERMISSIONS.moderate => Category::ACL_PERMISSIONS.moderate,
      Category::ACL_PERMISSIONS.manage_private_spaces =>
        Category::ACL_PERMISSIONS.manage_private_spaces,
    }.freeze

    def self.enabled?
      SiteSetting.enable_category_moderation_acl
    end

    def self.child_model = Category

    def self.parent_model = Category

    def self.parent_pairs
      Category.unscoped.select(
        "categories.id AS child_id, categories.parent_category_id AS parent_id",
      )
    end
  end
end
```

Core providers are listed in `Acl::Inheritance.core_providers` and must define `enabled?`. Plugin providers come from the registry, which only returns those of enabled plugins, so they don't need it.

```ruby
# Inside Acl::Inheritance
def self.providers
  core_providers.select(&:enabled?) + DiscoursePluginRegistry.acl_parent_providers
end

def self.core_providers
  [CategoryParents]
end
```

The hidden `enable_category_moderation_acl` site setting controls the category rollout and is off by default. While it is off, categories don't inherit or propagate grants, and stored category grants don't give anyone moderation access. Enable it in specs that cover category grants.

## How grants apply

**Apply to children?** controls an individual grant. On Support, QA and the product lead can both have the Moderator role. Enable propagation only for the product lead and Bugs inherits only the product lead's role. A local-only grant on an intermediate category has no effect farther down, where a farther ancestor can still pass down its grants. Ownership stays explicit on the target that grants it.

The nearest grant wins for each user or group. Give John a local role on Bugs and that supplies his role whether it gives him access for the first time or overrides an inherited role. Group grants at the same level still apply to him. The other members of his group can still inherit their role from Support. Resolve these overrides before filtering by permission so a farther grant can't reappear after the nearer one is filtered out.

Use [Guardian and the `AclTarget` scopes](backend-model.md#guardian-helpers) for effective access. Keep the resource's existing restrictions in the domain Guardian methods and list scopes. For categories that includes the existing rules for who can see the category, reply, and create topics.

## Saving and editing

Pass `apply_to_children: true` on each grant that should propagate in the local ACL submitted to `AccessControlList::Apply`. A missing or false flag makes the grant local. Mandatory grants and ownership stay local when saved. The service checks that the target type can propagate and saves and audits the change in the ACL transaction. Authorise the edit at the caller boundary.

Each stored ACL row still groups grantees by target and role. `AccessControlListPropagation` holds one row for each grantee whose grant propagates, keyed by ACL ID, grantee type, and grantee ID. On replacement the ACL IDs change, so the writer recreates the join rows in the same transaction.

See [the editor contract](frontend-d-access-control.md#inheritance) for the form value and inherited rows, and [the inheritance checks](testing-and-review.md#inheritance) for point, batch, list, and editor coverage.
