import Form from "discourse/components/form";

export default <template>
  <Form @layout="horizontal" as |form|>
    <form.Field
      @description="Shown in the header and in emails."
      @name="site_name"
      @showOptional={{false}}
      @title="Site name"
      @type="input"
      as |field|
    >
      <field.Control />
    </form.Field>
  </Form>
  <Form @layout="horizontal" as |form|>
    <form.Field
      @name="allow_uploads"
      @showOptional={{false}}
      @title="Allow uploads"
      @type="checkbox"
      as |field|
    >
      <field.Control />
    </form.Field>
  </Form>
</template>
