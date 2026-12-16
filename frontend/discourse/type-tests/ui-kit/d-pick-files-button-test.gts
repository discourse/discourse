import DPickFilesButton from "discourse/ui-kit/d-pick-files-button";

declare function onFilesPicked(files: FileList): void;

const Positives = <template>
  <DPickFilesButton @fileInputId="upload" />
  <DPickFilesButton
    class="x"
    @acceptedFormatsOverride=".csv"
    @icon="upload"
    @label="upload"
    @onFilesPicked={{onFilesPicked}}
    @showButton={{true}}
  />
</template>;

export default Positives;
