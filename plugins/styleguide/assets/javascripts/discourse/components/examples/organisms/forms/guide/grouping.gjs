import Form from "discourse/components/form";

export default <template>
  <Form as |form|>
    <form.Section
      @subtitle="A section starts a new part of the form."
      @title="Notifications"
    >
      <form.Field
        @name="digest"
        @showOptional={{false}}
        @title="Digest email"
        @type="input-email"
        as |field|
      >
        <field.Control />
      </form.Field>
      <form.Container
        @direction="column"
        @subtitle="A container looks like one more field."
        @title="Quiet hours"
      >
        <form.Field
          @name="quiet_from"
          @showOptional={{false}}
          @title="From"
          @type="input-time"
          as |field|
        >
          <field.Control />
        </form.Field>
        <form.Field
          @name="quiet_until"
          @showOptional={{false}}
          @title="Until"
          @type="input-time"
          as |field|
        >
          <field.Control />
        </form.Field>
      </form.Container>
    </form.Section>
  </Form>
</template>
