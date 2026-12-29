import Form from "discourse/components/form";

export default <template>
  <Form as |form|>
    <form.Container
      @direction="column"
      @format="large"
      @title="All fields are large"
    >
      <form.Field
        @name="street"
        @showOptional={{false}}
        @title="Street"
        @type="input"
        as |field|
      >
        <field.Control />
      </form.Field>
      <form.Field
        @name="city"
        @showOptional={{false}}
        @title="City"
        @type="input"
        as |field|
      >
        <field.Control />
      </form.Field>
      <form.Field
        @name="country"
        @showOptional={{false}}
        @title="Country"
        @type="input"
        as |field|
      >
        <field.Control />
      </form.Field>
    </form.Container>
    <form.Container @direction="column" @title="Only one field is large">
      <form.Field
        @name="first_name"
        @showOptional={{false}}
        @title="First name"
        @type="input"
        as |field|
      >
        <field.Control />
      </form.Field>
      <form.Field
        @name="last_name"
        @showOptional={{false}}
        @title="Last name"
        @type="input"
        as |field|
      >
        <field.Control />
      </form.Field>
      <form.Field
        @format="large"
        @name="job_title"
        @showOptional={{false}}
        @title="Job title"
        @type="input"
        as |field|
      >
        <field.Control />
      </form.Field>
    </form.Container>
  </Form>
</template>
