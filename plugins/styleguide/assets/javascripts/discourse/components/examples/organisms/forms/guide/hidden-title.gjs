import Form from "discourse/components/form";

export default <template>
  <Form as |form|>
    <form.Field
      @name="search_terms"
      @showOptional={{false}}
      @showTitle={{false}}
      @title="Search terms"
      @type="input"
      as |field|
    >
      <field.Control aria-label="Search terms" placeholder="Search terms" />
    </form.Field>
  </Form>
</template>
