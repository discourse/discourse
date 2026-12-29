import Form from "discourse/components/form";

export default <template>
  <Form as |form|>
    <form.Section @subtitle="Section subtitle" @title="Section title">
      Content
    </form.Section>
  </Form>
</template>
