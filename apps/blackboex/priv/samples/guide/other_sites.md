A [form]({{page:forms}}) or a [chat]({{page:chats}}) can be inside a site that you already have, such as your shop. People do not leave it, and need no account.

## Try it

You need no site for this:

1. Open [Contact us]({{form:contact}}) and choose **Publish**.
2. In the section **In your site**, choose **Try it in a site**. You see a page with the form inside it.
3. Send an answer. It arrives in the tab **Answers**, as any other.

Do the same with the [Support assistant]({{chat:support}}), after you [connect a provider]({{page:ai_providers}}). There, a button in the corner opens the chat.

## Put it in your site

1. In **Sites that can show it**, write the address of your site, such as `https://www.your-site.com`. Then choose **Save**.
2. Copy the **Code for the site**, and paste it in the HTML of your page.

| What | Where it appears |
|---|---|
| A form | In the place of the code, as tall as it needs |
| A chat | A button in the corner of the page, with the color of the chat |

In many tools that make sites, the code goes in a block of the type *HTML* or *Embed*. For a chat in all the pages, put it in the footer.

**Look** says if the form or the chat is dark or light. Choose the one of your site: the example of **Try it in a site** shows how it looks.

## Which sites

Only the ones in the list. Any other site shows nothing, even with the same code.

- `https://shop.example` is only this one. `https://www.shop.example` is another.
- `https://*.shop.example` is everything below `shop.example`.
- `http://localhost:3000` works too, while you build your site.

A page for **Only the project** needs a login, so it is never inside another site.

> [!TIP]
> When you choose **Stop**, the form or the chat goes away from your site too, and nothing breaks there.

## If it does not appear

The console of the browser then says "Blackboex: nothing to show here". Look at:

1. Is it published? The section **In your site** only has **Try it in a site** when it is.
2. Is the address in the list the same as in the browser, with `https://` and `www.`?
3. Does your site have a Content Security Policy? Then it must allow the address of this server in `script-src`, `connect-src` and `frame-src`.
4. Is your site `https`, and this server only `http`? Browsers refuse it. See [your own server]({{page:self_hosting}}).
