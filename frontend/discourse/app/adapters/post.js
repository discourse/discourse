import { underscore } from "@ember/string";
import RestAdapter, { Result } from "discourse/adapters/rest";
import { ajax } from "discourse/lib/ajax";

export default class PostAdapter extends RestAdapter {
  find(store, type, findArgs) {
    return super.find(store, type, findArgs).then(function (result) {
      return { post: result };
    });
  }

  getPayload(method, data) {
    if (!data.post?.form_tags && !data.post?.form_title) {
      return super.getPayload(method, data);
    }
    // JSON preserves an empty tag list when clearing the last tag.
    const {
      form_tags: tags,
      form_title: title,
      original_tags,
      original_title,
      ...post
    } = data.post;
    return {
      method,
      data: JSON.stringify({
        post,
        tags,
        original_tags,
        title,
        original_title,
      }),
      contentType: "application/json",
    };
  }

  createRecord(store, type, args) {
    const typeField = underscore(type);
    // "nested_post" is unrelated to the nested replies feature — it tells
    // the server to return the full JSON envelope ({post, action, success})
    // instead of the bare post object (legacy API compat).
    args.nested_post = true;
    return ajax(this.pathFor(store, type), {
      type: "POST",
      data: JSON.stringify(args),
      contentType: "application/json",
    }).then(function (json) {
      return new Result(json[typeField], json);
    });
  }
}
