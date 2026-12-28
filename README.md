# Radiant Drafts

Changes to live pages that wait for somebody to approve them, for Radiant CMS on
Rails 8.

Radiant saves a page straight to the site. With this extension the page form has
two more buttons, **Save for later** and **Send for approval**. They keep what
you've changed apart from the page, so the site stays as it is until an
administrator approves it.

It's being built in steps. This is the first: changes to pages that already
exist. For now sending a change is a choice, only administrators approve, and
nobody is emailed.

## Using it

**Making a change.** Edit a page as usual, then use **Save for later** or **Send
for approval** instead of Radiant's own buttons, with a note if you like. Several
people can each have a change to the same page. The page's form says when one is
waiting.

**The Changes tab.** Everybody sees their own changes. Administrators also see
everything that's been sent, with a count on the tab.

**Deciding.** A change shows what's different, by word, or side by side, or as a
preview of the page. *Look closely at* points out things that do more than change
words: scripts, forms, embedded pages, Radius tags, links to other sites, and
changes to the page's address, type or status. It's a help, not a guarantee, so
read the differences too. Then **Approve**, **Edit first**, or **Turn down** with
a reason.

**When the live page has changed too.** Changes to different parts of a page are
both kept. Where both changed the same part, whoever approves chooses.

**Undoing.** An approved change can be undone from its page under Changes. Only
what the change did is put back, and if that part has been edited since, you
choose.

## What a change includes

A page's title, address, breadcrumb, parts and their filters, fields, layout,
type, status and publishing date.

Who can see or edit the page, its attachments, and moving or deleting it aren't
included, and are done as before.

## Installing

```ruby
gem "radiant_drafts", github: "dsatch/radiant-drafts-extension", branch: "rails8"
```

Then `bundle install`, copy and run its migration, and restart.

The last ten decided changes to each page are kept, for undoing. Set
`drafts.keep_changes` for another number.

## How it works

A change is saved through the page form's own address, so anything that limits
who may edit a page limits changes to it. With the page permissions extension,
somebody limited to their group's pages can only make changes to those, and can't
add Radius tags.

The preview is drawn without being saved, in a frame where scripts and forms
can't run, as it has words in it that nobody has approved yet.

## Tests

`bundle exec rake test`

## Credits and licence

By Dean Satchell. MIT licence.
