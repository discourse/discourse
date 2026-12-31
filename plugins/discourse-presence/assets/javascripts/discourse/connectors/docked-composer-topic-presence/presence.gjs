import TopicPresenceDisplay from "../../components/topic-presence-display.gjs";

export default <template>
  <div class="docked-composer-presence">
    <TopicPresenceDisplay @avatarSize="small" @topic={{@outletArgs.model}} />
  </div>
</template>
