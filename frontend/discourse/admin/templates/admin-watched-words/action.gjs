import AdminWatchedWordsAction from "discourse/admin/components/admin-watched-words-action";

export default <template>
  <AdminWatchedWordsAction
    @actionKey={{@controller.actionNameKey}}
    @state={{@controller.adminWatchedWords.state}}
  />
</template>
