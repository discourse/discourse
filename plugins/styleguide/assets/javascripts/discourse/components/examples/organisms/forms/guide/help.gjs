import Form from "discourse/components/form";

export default <template>
  <Form as |form|>
    <form.Field
      @description="How often the data is fetched again. Shorter intervals use more of your API quota."
      @name="refresh"
      @showOptional={{false}}
      @title="Refresh interval"
      @type="input-number"
      as |field|
    >
      <field.Control @after="minutes" />
    </form.Field>
    <form.Field
      @helpText="For example: api.example.com"
      @name="api_host"
      @showOptional={{false}}
      @title="API host"
      @type="input"
      as |field|
    >
      <field.Control />
    </form.Field>
    <form.Field
      @name="retries"
      @showOptional={{false}}
      @title="Retries"
      @tooltip="Each retry waits twice as long as the one before."
      @type="input-number"
      as |field|
    >
      <field.Control />
    </form.Field>
  </Form>
</template>
