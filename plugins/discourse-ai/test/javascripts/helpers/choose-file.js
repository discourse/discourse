import sinon from "sinon";

/**
 * Answers the browser's file picker with a file, for pages that open one from
 * a hidden input.
 *
 * @param {string} content - the text of the chosen file.
 */
export default function chooseFile(content) {
  sinon.stub(HTMLInputElement.prototype, "click").callsFake(function () {
    const transfer = new DataTransfer();
    transfer.items.add(new File([content], "import.json"));
    this.files = transfer.files;
    this.dispatchEvent(new Event("change"));
  });
}
