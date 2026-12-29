import Form from "discourse/components/form";

const DATA = { current_name: "Lounge" };

function validateNewName(name, value, { data, addError }) {
  if (value === data.current_name) {
    addError(name, {
      title: "New name",
      message: "Choose a name that differs from the current one.",
    });
  }
}

export default <template>
  <Form @data={{DATA}} @validateOn="change" as |form|>
    <form.Field
      @helpText="Must be different from the current name, Lounge."
      @name="new_name"
      @showOptional={{false}}
      @title="New name"
      @type="input"
      @validate={{validateNewName}}
      as |field|
    >
      <field.Control />
    </form.Field>
    <form.Submit />
  </Form>
</template>
