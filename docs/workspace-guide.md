# Workspace guide

[Project wiki](README.md) / Workspace guide

## Bring a teammate into a workspace

1. Sign in and create a workspace from **Your workspaces**. The account that creates it becomes its owner.
2. Open **Members & invites**, enter the teammate's email, and copy the invitation link. Share it directly with the teammate.
3. Ask the teammate to open the link and sign in or register with the invited email. Each link can be used once and expires after seven days. If it expires, the owner can create a replacement.

## Run a piece of work through the board

Open the board and select **New work item**. Give the card a title, add the details your team needs, and save it. Drag the card to the next column as work progresses, or open its editor and change the status. Use **Configure board** to choose which columns count as complete. [Board controls and keyboard shortcuts](../README.md#use-the-kanban-board)

## Choose where to collaborate

Open **Documentation** to write a shared workspace page. Select **Create → Page**, give it a title, and publish. Hover over the title area or focus it with the keyboard to add an emoji, status, or header image. Search the directory by title or section, or share a saved page's URL with another workspace member. Use **Edit** to revise a page. If someone saved changes while you were writing, compare their saved version with your draft before saving again.

Open **Templates** to browse page and block templates. Search or filter the gallery, select a title to preview it, or choose **Use** to open it in the editor. The star on each card saves it to your personal **Starred templates**. Under **Manage templates**, create a reusable page or block for this workspace. Inside a draft, type `/` to insert a block, use the toolbar to format headings, lists and bold text, and open **Preview draft** before publishing.

Drop PNG, JPEG or WebP images into the attachment area, or choose files. Each page supports up to eight images of 2 MB each. Open **Preview draft** to check the images alongside your content. Use **@ Mention** to insert a teammate at the cursor. Publishing a new mention queues an email with a link to the page.

For email delivery, set `RESEND_API_KEY` and `MENTION_EMAIL_FROM` to a Resend API key and verified sender address in the web service environment. Recreate the web container after changing its environment. Pending emails are stored in PostgreSQL and delivery resumes when the provider is configured.

| When you need to… | Use |
| --- | --- |
| Discuss a card with the team | Open **Chat** and choose **Team chat**. The conversation persists across sessions. |
| Follow up with one person | Select their name under **Direct messages**. Only the two participants can read the conversation, and its history belongs to this workspace. |
| Sketch a design together | Open **Whiteboard**. If a teammate saves a conflicting revision, **Load latest** opens the shared version. **Use my draft** asks for confirmation before replacing it. |
| Talk through an issue | Open **Meetings**. Recording and transcript availability depend on the installation. See [meeting setup](meetings.md). |

## Workspace access

Members can use the shared tools and view the directory. The owner manages invitations and removes members. Owners and admins can delete a workspace from **Your workspaces** by confirming its exact name. Deletion permanently removes its work and conversations. [Membership and deletion details](../README.md#accounts-and-workspaces)
