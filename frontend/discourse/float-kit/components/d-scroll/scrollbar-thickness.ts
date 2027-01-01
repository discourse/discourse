const measuredDocuments = new WeakMap<Document, number>();

export default function ensureScrollbarThickness(ownerDocument: Document) {
  const body = ownerDocument?.body;
  if (!body) {
    return;
  }

  let thickness = measuredDocuments.get(ownerDocument);

  if (thickness === undefined) {
    const measurer = ownerDocument.createElement("div");
    measurer.setAttribute("data-d-scroll", "scrollbar-measurer");
    body.append(measurer);
    thickness = measurer.offsetWidth - measurer.clientWidth;
    measurer.remove();
    measuredDocuments.set(ownerDocument, thickness);
  }

  body.style.setProperty("--d-scroll-ua-scrollbar-thickness", `${thickness}px`);
}
