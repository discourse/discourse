import CreateCategoryChannelButton from "../../components/chat/create-category-channel-button.gjs";

const CreateCategoryChatChannel = <template>
  <CreateCategoryChannelButton @category={{@outletArgs.category}} />
</template>;

export default CreateCategoryChatChannel;
