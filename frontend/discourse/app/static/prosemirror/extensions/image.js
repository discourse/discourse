import {
  lookupCachedUploadUrl,
  lookupUncachedUploadUrls,
  MISSING,
} from "pretty-text/upload-short-url";
import { ajax } from "discourse/lib/ajax";
import discourseDebounce from "discourse/lib/debounce";
import { authorizesOneOrMoreImageExtensions } from "discourse/lib/uploads";
import { isNumeric } from "discourse/lib/utilities";
import { i18n } from "discourse-i18n";
import MediaNodeView from "../components/media-node-view.gjs";
import { getChangedRanges } from "../lib/plugin-utils.js";

const PLACEHOLDER_IMG = "/images/transparent.png";

function extractFileExtension(url) {
  return url?.match(/\.([a-z0-9]+)(?:\?|$)/i)?.[1] || "";
}

function buildUploadShortUrl(base62Sha1, url) {
  const ext = extractFileExtension(url);
  return `upload://${base62Sha1}${ext ? `.${ext}` : ""}`;
}

const ALT_TEXT_REGEX =
  /^(.*?)(?:\|(\d{1,4}x\d{1,4}))?(?:,\s*(\d{1,3})%)?(?:\|(.*))?$/;

const UPLOAD_TIMEOUT = 30_000;

/** @type {RichEditorExtension} */
const extension = {
  markdownItRules: ["image"],
  nodeViews: {
    image: {
      component: MediaNodeView,
      shouldRender: ({ node }) => node.attrs.extras !== "audio",
    },
  },

  nodeSpec: {
    image: {
      inline: true,
      attrs: {
        src: { default: "" },
        alt: { default: null },
        title: { default: null },
        width: { default: null },
        height: { default: null },
        originalSrc: { default: null },
        extras: { default: null },
        scale: { default: null },
        placeholder: { default: null },
      },
      group: "inline",
      draggable: true,
      parseDOM: [
        {
          priority: 70,
          tag: "a.lightbox",
          getAttrs(dom) {
            const img = dom.querySelector("img");
            if (!img) {
              return false;
            }

            const href = dom.getAttribute("href");
            const title = dom.getAttribute("title") || img.getAttribute("alt");
            const base62Sha1 = img.dataset.base62Sha1;

            const originalSrc = base62Sha1
              ? buildUploadShortUrl(base62Sha1, href)
              : href;

            return {
              src: img.getAttribute("src"),
              originalSrc,
              alt: title,
              width: img.getAttribute("width"),
              height: img.getAttribute("height"),
            };
          },
        },
        {
          tag: "img[src]",
          getAttrs(dom) {
            const src = dom.getAttribute("src");
            if (!src || dom.classList.contains("avatar")) {
              return false;
            }

            const originalSrc =
              dom.dataset.origSrc ||
              (dom.dataset.base62Sha1 &&
                buildUploadShortUrl(dom.dataset.base62Sha1, src));

            const extras = dom.hasAttribute("data-thumbnail")
              ? "thumbnail"
              : undefined;

            return {
              src,
              title: dom.getAttribute("title")?.replace(/\n/g, " "),
              alt: dom.getAttribute("alt")?.replace(/\n/g, " "),
              width: dom.getAttribute("width"),
              height: dom.getAttribute("height"),
              originalSrc,
              extras,
              scale: dom.getAttribute("data-scale"),
              placeholder: dom.dataset.placeholder || null,
            };
          },
        },
        {
          tag: "audio source[data-orig-src]",
          getAttrs(dom) {
            return {
              originalSrc: dom.getAttribute("data-orig-src"),
              extras: "audio",
            };
          },
        },
        {
          tag: "div[data-video-src]",
          getAttrs(dom) {
            const { origSrc, videoBase62Sha1, videoSrc } = dom.dataset;

            return {
              src: videoSrc,
              originalSrc:
                origSrc ||
                (videoBase62Sha1 &&
                  buildUploadShortUrl(videoBase62Sha1, videoSrc)),
              extras: "video",
            };
          },
        },
        {
          tag: "div.onebox-placeholder-container[data-orig-src]",
          getAttrs(dom) {
            return {
              src: "/404",
              alt: dom.dataset.alt || null,
              originalSrc: dom.dataset.origSrc,
              title: dom.dataset.title || null,
              extras: "video",
            };
          },
        },
      ],
      toDOM(node) {
        if (node.attrs.extras === "audio") {
          return [
            "audio",
            { preload: "metadata", controls: false, tabindex: -1 },
            ["source", { "data-orig-src": node.attrs.originalSrc }],
          ];
        }

        if (node.attrs.extras === "video") {
          return [
            "div",
            {
              class: "onebox-placeholder-container",
              "data-alt": node.attrs.alt,
              "data-orig-src": node.attrs.originalSrc,
              "data-title": node.attrs.title,
            },
            ["span", { class: "placeholder-icon video" }],
          ];
        }

        const { originalSrc, extras, scale, placeholder, ...attrs } =
          node.attrs;
        attrs["data-orig-src"] = originalSrc;

        if (extras === "thumbnail") {
          attrs["data-thumbnail"] = true;
        }

        if (scale !== null) {
          attrs["data-scale"] = scale;
        }

        if (placeholder !== null) {
          attrs["data-placeholder"] = placeholder;
        }

        return ["img", attrs];
      },
    },
  },

  parse: {
    image: {
      node: "image",
      getAttrs(token) {
        const [, altText, dimensions, percent, extras] =
          token.content.match(ALT_TEXT_REGEX);

        const [width, height] = dimensions?.split("x") ?? [];

        return {
          src: token.attrGet("src"),
          title: token.attrGet("title"),
          alt: altText,
          originalSrc: token.attrGet("data-orig-src"),
          width,
          height,
          scale:
            percent && isNumeric(percent) ? parseInt(percent, 10) : undefined,
          extras,
        };
      },
    },
  },

  serializeNode: {
    image(state, node) {
      if (node.attrs.placeholder) {
        return;
      }

      const src = node.attrs.originalSrc ?? node.attrs.src ?? "";

      if (src.startsWith("data:")) {
        state.write("[image]");
        return;
      }

      const alt = (node.attrs.alt || "").replace(/([\\[\]`])/g, "\\$1");
      const scale = node.attrs.scale ? `, ${node.attrs.scale}%` : "";
      const dimensions =
        node.attrs.width && node.attrs.height
          ? `|${node.attrs.width}x${node.attrs.height}${scale}`
          : "";
      const extras = node.attrs.extras ? `|${node.attrs.extras}` : "";
      const escapedSrc = src.replace(/[\(\)]/g, "\\$&");
      const title = node.attrs.title
        ? ' "' + node.attrs.title.replace(/[\\"[]/g, "\\$&") + '"'
        : "";

      state.write(
        `![${alt}${dimensions}${extras}](${escapedSrc}${title})`.replace(
          /[\r\n]+/g,
          " "
        )
      );
    },
  },

  inputRules: ({
    utils: { convertFromMarkdown },
    pmState: { NodeSelection },
  }) => {
    return {
      match: /!\[[^\]]*\]\([^\s]+\)$/,
      handler: (state, match, start, end) => {
        const tr = state.tr;

        return tr
          .replaceWith(start, end, convertFromMarkdown(match[0]))
          .setSelection(NodeSelection.create(tr.doc, start + 2))
          .scrollIntoView();
      },
    };
  },

  plugins({ pmState: { Plugin, NodeSelection, TextSelection }, getContext }) {
    const shortUrlResolver = new Plugin({
      state: {
        init() {
          return [];
        },
        apply(tr, value) {
          let updated = value
            .map(({ pos, src }) => ({ pos: tr.mapping.map(pos), src }))
            .filter(({ pos }) => pos !== null);

          getChangedRanges(tr).forEach(({ new: { from, to } }) => {
            tr.doc.nodesBetween(from, to, (node, pos) => {
              if (node.type.name === "image" && node.attrs.originalSrc) {
                if (node.attrs.src.endsWith(PLACEHOLDER_IMG)) {
                  updated.push({ pos, src: node.attrs.originalSrc });
                } else {
                  updated = updated.filter(
                    (u) => u.src !== node.attrs.originalSrc
                  );
                }
              }
            });
          });

          return updated;
        },
      },

      view() {
        const processUrls = async (view) => {
          const unresolvedUrls = shortUrlResolver.getState(view.state);
          if (!unresolvedUrls.length) {
            return;
          }

          const resolvedUrls = {};
          const uncachedSrcs = [];

          for (const { src } of unresolvedUrls) {
            const cachedUrl = lookupCachedUploadUrl(src).url;
            if (cachedUrl === MISSING) {
              continue;
            } else if (cachedUrl) {
              resolvedUrls[src] = cachedUrl;
            } else {
              uncachedSrcs.push(src);
            }
          }

          if (uncachedSrcs.length > 0) {
            const results = await lookupUncachedUploadUrls(uncachedSrcs, ajax);

            for (const result of results) {
              if (result?.url && result?.short_url) {
                resolvedUrls[result.short_url] = result.url;
              }
            }
          }

          const tr = view.state.tr.setMeta("addToHistory", false);

          for (const { pos, src } of unresolvedUrls) {
            const url = resolvedUrls[src];

            if (!url) {
              continue;
            }

            const node = view.state.doc.nodeAt(pos);
            if (!node || node.type.name !== "image") {
              continue;
            }

            tr.setNodeMarkup(pos, null, { ...node.attrs, src: url });
          }

          view.dispatch(tr);
        };

        return {
          update: (view, prevState) => {
            if (prevState.doc.eq(view.state.doc)) {
              return;
            }
            discourseDebounce(null, processUrls, view, 100);
          },
        };
      },
    });

    const avoidTextInputRemoval = new Plugin({
      props: {
        handleTextInput(view, from, to, text) {
          const { state } = view;
          const { selection } = state;

          if (
            selection instanceof NodeSelection &&
            selection.node.type.name === "image"
          ) {
            view.dispatch(
              state.tr
                .setSelection(TextSelection.create(state.doc, selection.to - 1))
                .insertText(text)
            );

            return true;
          }

          return false;
        },
      },
    });

    const dataImageUploader = new Plugin({
      state: {
        init() {
          return new Map(); // dataURI -> Set of positions
        },
        apply(tr, dataURIMap) {
          if (!tr.docChanged) {
            return dataURIMap;
          }

          const updated = new Map();
          tr.doc.descendants((node, pos) => {
            if (
              node.type.name === "image" &&
              node.attrs.src?.startsWith("data:")
            ) {
              const positions = updated.get(node.attrs.src) || new Set();
              positions.add(pos);
              updated.set(node.attrs.src, positions);
            }
          });

          return updated;
        },
      },

      view() {
        const { appEvents, siteSettings } = getContext();
        const pendingUploads = new Set();
        const processingDataURIs = new Set();

        const fileNameFor = (dataURI) => {
          const mimeMatch = dataURI.match(/data:image\/([^;]+)/);
          let fileExtension = "png";
          if (mimeMatch) {
            const remap = { jpeg: "jpg" };
            const ext = mimeMatch[1].toLowerCase();
            fileExtension = remap[ext] || ext;
          }

          return `image-${Date.now()}-${Math.random().toString(36).substr(2, 9)}.${fileExtension}`;
        };

        // A host with its own uploader takes all of a paste's images in one
        // batch, as attachments, or declines them, leaving the same text as a
        // disallowed image. Its uploader enforces its own limits.
        const uploadToHost = async (dataURIs, view, uploadFiles) => {
          dataURIs.forEach((dataURI) => processingDataURIs.add(dataURI));

          try {
            const results = await Promise.allSettled(
              dataURIs.map(async (dataURI) => {
                const blob = await (await fetch(dataURI)).blob();
                return new File([blob], fileNameFor(dataURI), {
                  type: blob.type,
                });
              })
            );
            if (view.isDestroyed) {
              return;
            }

            const files = results
              .filter(({ status }) => status === "fulfilled")
              .map(({ value }) => value);
            const accepted = files.length > 0 && uploadFiles(files) !== false;

            const dataURIMap = dataImageUploader.getState(view.state);
            const tr = view.state.tr;
            dataURIs
              .flatMap((dataURI, index) =>
                [...(dataURIMap.get(dataURI) ?? [])].map((pos) => ({
                  pos,
                  uploaded: accepted && results[index].status === "fulfilled",
                }))
              )
              .sort((a, b) => b.pos - a.pos)
              .forEach(({ pos, uploaded }) => {
                const end = pos + view.state.doc.nodeAt(pos).nodeSize;
                if (uploaded) {
                  tr.delete(pos, end);
                } else {
                  tr.replaceWith(
                    pos,
                    end,
                    view.state.schema.text(i18n("composer.image"))
                  );
                }
              });
            if (tr.docChanged) {
              view.dispatch(tr);
            }
          } finally {
            dataURIs.forEach((dataURI) => processingDataURIs.delete(dataURI));
          }
        };

        const uploadDataImage = async (dataURI, view) => {
          if (
            processingDataURIs.has(dataURI) ||
            pendingUploads.size >= siteSettings.simultaneous_uploads
          ) {
            return;
          }

          const { currentUser, uploadFiles } = getContext();
          // stop earlier if image extensions aren't allowed, or nothing is
          // around to upload them
          if (
            !authorizesOneOrMoreImageExtensions(
              currentUser?.staff,
              siteSettings
            ) ||
            (!uploadFiles && !appEvents.has("composer:add-files"))
          ) {
            const tr = view.state.tr;
            const dataURIMap = dataImageUploader.getState(view.state);

            const positions = [...dataURIMap.get(dataURI)].sort(
              (a, b) => b - a
            );
            positions.forEach((pos) => {
              const node = view.state.doc.nodeAt(pos);
              tr.replaceWith(
                pos,
                pos + node.nodeSize,
                view.state.schema.text(i18n("composer.image"))
              );
            });

            if (tr.docChanged) {
              view.dispatch(tr);
            }
            return;
          }

          processingDataURIs.add(dataURI);

          const fileName = fileNameFor(dataURI);

          pendingUploads.add(fileName);

          const res = await fetch(dataURI);
          const blob = await res.blob();
          const file = new File([blob], fileName, { type: blob.type });
          file.id = fileName;

          const handleSuccess = (uploadedFileName, upload) => {
            if (uploadedFileName === fileName && pendingUploads.has(fileName)) {
              if (!upload?.short_url && !upload?.url) {
                return handleError(fileName);
              }

              const tr = view.state.tr;
              const dataURIMap = dataImageUploader.getState(view.state);

              dataURIMap.get(dataURI)?.forEach((pos) => {
                const node = view.state.doc.nodeAt(pos);
                tr.setNodeMarkup(pos, null, {
                  ...node.attrs,
                  alt:
                    node.attrs.alt ||
                    i18n("upload_selector.default_image_alt_text"),
                  src: upload.url || upload.short_url,
                  originalSrc: upload.short_url || upload.url,
                });
              });

              if (tr.docChanged) {
                view.dispatch(tr);
              }
              cleanup();
            }
          };

          const handleError = (uploadedFileName) => {
            if (
              (uploadedFileName === fileName || !uploadedFileName) &&
              pendingUploads.has(fileName)
            ) {
              const tr = view.state.tr;
              const dataURIMap = dataImageUploader.getState(view.state);

              const positions = [...dataURIMap.get(dataURI)].sort(
                (a, b) => b - a
              );
              positions.forEach((pos) => {
                const node = view.state.doc.nodeAt(pos);
                tr.replaceWith(
                  pos,
                  pos + node.nodeSize,
                  view.state.schema.text("[Upload failed]")
                );
              });

              if (tr.docChanged) {
                view.dispatch(tr);
              }
              cleanup();
            }
          };

          const cleanup = () => {
            pendingUploads.delete(fileName);
            processingDataURIs.delete(dataURI);
            appEvents.off("composer:upload-success", handleSuccess);
            appEvents.off("composer:upload-error", handleError);

            // Process remaining queued uploads now that a slot is free
            processQueuedUploads(view);
          };

          appEvents.on("composer:upload-success", handleSuccess);
          appEvents.on("composer:upload-error", handleError);

          appEvents.trigger("composer:add-files", [file], {
            skipPlaceholder: true,
          });

          setTimeout(() => {
            if (pendingUploads.has(fileName)) {
              handleError(fileName);
            }
          }, UPLOAD_TIMEOUT);
        };

        const processQueuedUploads = (view) => {
          const dataURIMap = dataImageUploader.getState(view.state);

          const { currentUser, uploadFiles } = getContext();
          if (
            uploadFiles &&
            authorizesOneOrMoreImageExtensions(currentUser?.staff, siteSettings)
          ) {
            const queued = [...dataURIMap.keys()].filter(
              (dataURI) => !processingDataURIs.has(dataURI)
            );
            if (queued.length) {
              uploadToHost(queued, view, uploadFiles);
            }
            return;
          }

          for (const dataURI of dataURIMap.keys()) {
            if (!processingDataURIs.has(dataURI)) {
              if (pendingUploads.size >= siteSettings.simultaneous_uploads) {
                break;
              }

              uploadDataImage(dataURI, view);
            }
          }
        };

        return {
          update(view) {
            processQueuedUploads(view);
          },
        };
      },
    });

    return [shortUrlResolver, avoidTextInputRemoval, dataImageUploader];
  },
};

export default extension;
