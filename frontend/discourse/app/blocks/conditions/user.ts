import { service } from "@ember/service";
import type User from "discourse/models/user";
import { BlockCondition, type ConditionContext } from "./condition.ts";
import { blockCondition } from "./decorator.ts";

/** Args accepted by the `user` condition. */
interface UserConditionArgs {
  /** Path to a user object in outlet args (e.g., `@outletArgs.user`). */
  source?: string;

  /** If true, passes for logged-in users (or if source matches currentUser). */
  loggedIn?: boolean;

  /** If true, passes only for admin users. */
  admin?: boolean;

  /** If true, passes only for moderators (includes admins). */
  moderator?: boolean;

  /** If true, passes only for staff members. */
  staff?: boolean;

  /** Minimum trust level required (0-4). */
  minTrustLevel?: number;

  /** Maximum trust level allowed (0-4). */
  maxTrustLevel?: number;

  /** User must be in at least one of these groups (OR logic). */
  groups?: string[];
}

/**
 * The minimal shape read from a resolved user object, whether it's the
 * `currentUser` service or an arbitrary user-shaped value from outlet args
 * (e.g. a topic's author).
 */
interface UserLike {
  id?: number | string;
  admin?: boolean;
  moderator?: boolean;
  staff?: boolean;
  trust_level?: number | null;
  groups?: Array<{ name?: string }>;
}

/**
 * A condition that evaluates based on user state.
 *
 * Supports checking login status, trust level, admin/moderator status, and group membership.
 * By default, checks the current logged-in user. Use `source` to check a different user
 * object from outlet args.
 *
 * **Important: Multiple conditions use AND logic.** All specified conditions must be satisfied
 * for the condition to pass. For example, `{ minTrustLevel: 2, groups: ["beta-testers"] }` requires
 * the user to have trust level 2+ AND be a member of the beta-testers group.
 *
 * The only exception is the `groups` array itself, which uses OR logic internally
 * (user must be in at least ONE of the specified groups).
 *
 * ## Condition Configuration Properties
 *
 * These properties are passed as an args object to `evaluate()`:
 *
 * | Property        | Type       | Description                                                           |
 * |-----------------|------------|-----------------------------------------------------------------------|
 * | `source`        | `string`   | Optional. Path to user object in outlet args (e.g., `@outletArgs.user`)|
 * | `loggedIn`      | `boolean`  | If true, passes for logged-in users (or if source matches currentUser)|
 * | `admin`         | `boolean`  | If true, passes only for admin users                                  |
 * | `moderator`     | `boolean`  | If true, passes only for moderators (includes admins)                 |
 * | `staff`         | `boolean`  | If true, passes only for staff members                                |
 * | `minTrustLevel` | `number`   | Minimum trust level required (0-4)                                    |
 * | `maxTrustLevel` | `number`   | Maximum trust level allowed (0-4)                                     |
 * | `groups`        | `string[]` | User must be in at least one of these groups (OR logic)               |
 *
 * @example
 * ```
 * // Logged-in users only
 * { type: "user", loggedIn: true }
 * ```
 *
 * @example
 * ```
 * // Anonymous users only
 * { type: "user", loggedIn: false }
 * ```
 *
 * @example
 * ```
 * // Admin users only
 * { type: "user", admin: true }
 * ```
 *
 * @example
 * ```
 * // Trust level 2+ AND in specific groups
 * { type: "user", minTrustLevel: 2, groups: ["beta-testers", "power-users"] }
 * ```
 *
 * @example
 * ```
 * // Check a user from outlet args instead of currentUser
 * { type: "user", source: "@outletArgs.topicAuthor", admin: true }
 * ```
 *
 * @example
 * ```
 * // Check if source user IS the current logged-in user
 * { type: "user", source: "@outletArgs.post.user", loggedIn: true }
 * ```
 *
 * @example
 * ```
 * // Check if source user is NOT the current user (e.g., for "follow" button)
 * { type: "user", source: "@outletArgs.user", loggedIn: false }
 * ```
 */
@blockCondition({
  type: "user",
  displayName: "User",
  description: "Match by login state, trust level, group membership, or role.",
  sourceType: "outletArgs",
  args: {
    loggedIn: { type: "boolean" },
    admin: { type: "boolean" },
    moderator: { type: "boolean" },
    staff: { type: "boolean" },
    minTrustLevel: { type: "number", min: 0, max: 4, integer: true },
    maxTrustLevel: { type: "number", min: 0, max: 4, integer: true },
    groups: { type: "array", itemType: "string" },
  },
  constraints: {
    atLeastOne: [
      "loggedIn",
      "admin",
      "moderator",
      "staff",
      "minTrustLevel",
      "maxTrustLevel",
      "groups",
    ],
  },
  validate(args) {
    const {
      loggedIn,
      admin,
      moderator,
      staff,
      minTrustLevel,
      maxTrustLevel,
      groups,
    } = args as UserConditionArgs;

    // Check for loggedIn: false with user-specific conditions
    if (loggedIn === false) {
      const hasUserConditions =
        admin !== undefined ||
        moderator !== undefined ||
        staff !== undefined ||
        minTrustLevel !== undefined ||
        maxTrustLevel !== undefined ||
        groups?.length;

      if (hasUserConditions) {
        return (
          "Cannot use `loggedIn: false` with user-specific conditions " +
          "(admin, moderator, staff, minTrustLevel, maxTrustLevel, groups). " +
          "Anonymous users cannot have these properties."
        );
      }
    }

    // Check for minTrustLevel > maxTrustLevel
    if (
      minTrustLevel !== undefined &&
      maxTrustLevel !== undefined &&
      minTrustLevel > maxTrustLevel
    ) {
      return (
        `\`minTrustLevel\` (${minTrustLevel}) cannot be greater than ` +
        `\`maxTrustLevel\` (${maxTrustLevel}). No user can satisfy this condition.`
      );
    }

    return null;
  },
})
export default class BlockUserCondition extends BlockCondition {
  @service declare currentUser: User | null;

  /**
   * Returns the currentUser service as the default source.
   */
  get defaultSource(): User | null {
    return this.currentUser;
  }

  /**
   * Evaluates whether the user condition passes.
   *
   * When `context.simulation.user` is set and `args.source` is not provided,
   * the simulated user replaces the real `currentUser`, so condition-gated
   * visibility can be previewed under a hypothetical viewer.
   *
   * @param args - The condition arguments.
   * @param context - Evaluation context.
   * @returns True if the condition passes.
   */
  evaluate(args: Record<string, unknown>, context?: ConditionContext): boolean {
    const {
      loggedIn,
      admin,
      moderator,
      staff,
      minTrustLevel,
      maxTrustLevel,
      groups,
    } = args as UserConditionArgs;

    // When the caller provided an explicit `source`, treat it as the user to
    // check against (overrides simulation). When `source` is absent, the
    // condition is asking about the current viewer — and that's where the
    // simulated identity kicks in. The check uses `in` so an
    // explicit `null` (meaning "simulated as anonymous") wins over the real
    // `currentUser` service.
    const user = (
      args.source !== undefined
        ? this.getSourceValue(args, context)
        : context?.simulation && "user" in context.simulation
          ? context.simulation.user
          : this.currentUser
    ) as UserLike | null | undefined;

    // Check login state or current user match (when source is provided)
    if (loggedIn !== undefined) {
      if (args.source !== undefined) {
        // When source is provided, check if source user IS the current user
        const isCurrentUser = this.#isSameUser(user, this.currentUser);
        if (loggedIn === true && !isCurrentUser) {
          return false;
        }
        if (loggedIn === false && isCurrentUser) {
          return false;
        }
      } else {
        // Check if there is a logged-in user
        if (loggedIn === true && !user) {
          return false;
        }
        if (loggedIn === false && user) {
          return false;
        }
      }
    }

    // All other checks require a user
    if (!user) {
      // If loggedIn: false was specified, no user passes
      if (loggedIn === false) {
        return true;
      }

      // If user-specific conditions are specified, no user cannot satisfy them
      const hasUserSpecificConditions =
        admin !== undefined ||
        moderator !== undefined ||
        staff !== undefined ||
        minTrustLevel !== undefined ||
        maxTrustLevel !== undefined ||
        groups?.length;

      if (hasUserSpecificConditions) {
        return false;
      }

      // This line is effectively unreachable: the `atLeastOne` constraint requires
      // at least one arg, and all possible args are handled above (loggedIn, user-specific
      // conditions). It's added just for defensive safety in case any of the constraints are
      // altered in the future.
      return loggedIn === undefined;
    }

    // Check admin status
    if (admin === true && !user.admin) {
      return false;
    }

    // Check moderator status (admins are also moderators)
    if (moderator === true && !user.moderator && !user.admin) {
      return false;
    }

    // Check staff status
    if (staff === true && !user.staff) {
      return false;
    }

    // Check trust level range. An unknown level satisfies no bound, like a missing user.
    const trustLevel = user.trust_level;
    if (
      minTrustLevel !== undefined &&
      (trustLevel == null || trustLevel < minTrustLevel)
    ) {
      return false;
    }
    if (
      maxTrustLevel !== undefined &&
      (trustLevel == null || trustLevel > maxTrustLevel)
    ) {
      return false;
    }

    // Check group membership
    if (groups?.length && !this.#isInAnyGroup(user, groups)) {
      return false;
    }

    return true;
  }

  /**
   * Checks if two user objects represent the same user by comparing their ids.
   * Used when `source` is provided with `loggedIn` to check if the source user
   * is the current logged-in user.
   */
  #isSameUser(
    user1: UserLike | null | undefined,
    user2: UserLike | null | undefined
  ): boolean {
    if (!user1 || !user2) {
      return false;
    }
    if (user1.id != null && user2.id != null) {
      return user1.id === user2.id;
    }
    return user1 === user2;
  }

  /**
   * Checks if a user is a member of at least one of the specified groups.
   * This implements OR logic for group membership: if the user belongs to any of
   * the provided groups, the check passes.
   */
  #isInAnyGroup(user: UserLike, groupNames: string[]): boolean {
    // Extract the names of all groups the user belongs to
    const userGroups = user.groups?.map((g) => g.name) || [];
    // Check if any of the required group names appear in the user's groups
    return groupNames.some((name) => userGroups.includes(name));
  }
}
