import Form from "discourse/components/form";

export default <template>
  <Form as |form|>
    <form.Field
      @description="People who join after this limit is reached are put on the waiting list, and get a message when a place opens up."
      @format="small"
      @labelFormat="full"
      @name="max_members"
      @showOptional={{false}}
      @title="Maximum members"
      @type="input-number"
      as |field|
    >
      <field.Control />
    </form.Field>
  </Form>
</template>
