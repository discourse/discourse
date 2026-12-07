require 'json'
require 'date'

admin =
  User.find_by(username: "System-Wisbees") ||
  User.where(admin: true).where("id > 0").first ||
  User.find_by(username: "system") ||
  User.first
parent_cat = Category.find(5) # IPO & NFO
closed_cat = Category.find_by(parent_category_id: parent_cat.id, slug: "closed-past-ipos") || Category.find(12)

tag_wisbees  = Tag.find_or_create_by!(name: "wisbees")
tag_ipo      = Tag.find_or_create_by!(name: "ipo")
tag_open     = Tag.find_or_create_by!(name: "open-ipo")
tag_upcoming = Tag.find_or_create_by!(name: "upcoming-ipo")
tag_closed   = Tag.find_or_create_by!(name: "closed-ipo")
tag_nfo      = Tag.find_or_create_by!(name: "nfo")
tag_open_nfo = Tag.find_or_create_by!(name: "open-nfo")
tag_closed_nfo = Tag.find_or_create_by!(name: "closed-nfo")
skip_about_topic_ids = [parent_cat.topic_id, closed_cat.topic_id].compact

# 0. Deduplicate any exact-title auto-synced zero-reply duplicate topics & remove legacy non-Book-Building BSE topics (RI/OTB/BuyBack/DPI)
dup_scope = Topic.where(category_id: [parent_cat.id, closed_cat.id], deleted_at: nil, archetype: "regular")
                 .where.not(id: skip_about_topic_ids)
                 .order(:id)
seen_titles = {}
non_bb_regex = /– BSE (?:MainBoard|SME|Debt) (?:RI|OTB|BuyBack|DPI|OFS|IPP|FPO|CMN|ZCZP) Details/i
dup_scope.find_each do |t|
  next if t.title.to_s.start_with?("About the ")
  if t.title.to_s.match?(non_bb_regex) && t.posts_count <= 1
    puts "Removing non-Book-Building 0-reply topic ##{t.id} ('#{t.title}')"
    if t.first_post
      PostDestroyer.new(admin, t.first_post, context: "Filtering strictly to Public Issue-Book Building & Groww IPOs").destroy
    else
      t.trash!(admin)
    end
    next
  end
  tk = t.title.to_s.downcase.strip
  if seen_titles[tk] && t.posts_count <= 1
    puts "Removing duplicate 0-reply topic ##{t.id} ('#{t.title}', original=##{seen_titles[tk].id})"
    if t.first_post
      PostDestroyer.new(admin, t.first_post, context: "Removing duplicate auto-synced IPO topic").destroy
    else
      t.trash!(admin)
    end
  else
    seen_titles[tk] ||= t
  end
end

def encode_url(url)
  return "" if url.nil? || url.strip.empty?
  url.strip.gsub(" ", "%20")
end

def parse_date(str)
  return nil if str.nil? || str.strip.empty?
  ['%d-%m-%Y', '%d/%m/%Y', '%d %b %Y', '%d-%b-%Y', '%Y-%m-%d'].each do |fmt|
    begin
      return Date.strptime(str.strip, fmt)
    rescue => _e
    end
  end
  nil
end

def norm_name(str)
  str.to_s.downcase.gsub("&", " ")
    .gsub(/\b(limited|ltd|private|pvt|ipo|and|india)\b\.?/, " ")
    .gsub(/[^a-z0-9]+/, " ").strip
end

def find_topic_for_name(names, search_cats = nil)
  candidates = Array(names).map { |x| x.to_s.strip }.reject(&:empty?).uniq
  return nil if candidates.empty?

  base_scope = Topic.where(deleted_at: nil, archetype: "regular")
                    .where.not("title LIKE ?", "About the % category")
  scope = search_cats.present? ? base_scope.where(category_id: Array(search_cats)) : base_scope
  scope = scope.order(:id)

  candidates.each do |clean|
    base = clean.sub(/\s+(limited|ltd\.?)\z/i, "").strip
    amp_alt = base.gsub("&", "and")
    and_alt = base.gsub(/\band\b/i, "&")

    found = scope.where("title ILIKE ?", "%#{clean}%").first ||
            (base.length >= 4 ? scope.where("title ILIKE ?", "%#{base}%").first : nil) ||
            (amp_alt != base && amp_alt.length >= 4 ? scope.where("title ILIKE ?", "%#{amp_alt}%").first : nil) ||
            (and_alt != base && and_alt.length >= 4 ? scope.where("title ILIKE ?", "%#{and_alt}%").first : nil)
    return found if found
  end

  cand_norms = candidates.map { |c| norm_name(c) }.select { |nk| nk.length >= 5 }.uniq
  return nil if cand_norms.empty?

  scope.each do |t|
    tn = norm_name(t.title)
    return t if cand_norms.any? { |nk| tn.start_with?(nk) || tn.include?(nk) }
  end
  nil
end

def build_kpi_markdown(u)
  kpi = u["kpi_metrics"] || {}
  rev = kpi["revenue_cr"] || {}
  eb = kpi["ebitda_cr"] || {}
  pat = kpi["pat_cr"] || {}
  roe = kpi["roe_pct"] || {}
  roce = kpi["roce_pct"] || {}
  de = kpi["debt_equity"] || {}

  all_cols = (rev.keys + eb.keys + pat.keys + roe.keys + roce.keys + de.keys).uniq
  fys = all_cols.select { |c| c.match?(/\A20\d{2}\z/) }.sort
  interims = (all_cols - fys).sort
  cols = fys + interims

  return "" if cols.empty?

  hdr_labels = cols.map { |c| c.match?(/\A20\d{2}\z/) ? "FY #{c}" : c }
  fmt_cr = ->(h, c) { v = h[c]; v.nil? ? "—" : "₹#{'%.2f' % v}" }
  fmt_pct = ->(h, c) { v = h[c]; v.nil? ? "—" : "#{'%.2f' % v}%" }
  fmt_x = ->(h, c) { v = h[c]; v.nil? ? "—" : "#{'%.2f' % v}x" }

  out = "\n### Key Performance Indicators (Red Herring Prospectus)\n"
  out += "| KPI Metric | #{hdr_labels.join(' | ')} |\n"
  out += "| :--- | #{hdr_labels.map { ':---' }.join(' | ')} |\n"
  out += "| **Revenue (₹ Cr)** | #{cols.map { |c| fmt_cr.call(rev, c) }.join(' | ')} |\n" if rev.any?
  out += "| **EBITDA (₹ Cr)** | #{cols.map { |c| fmt_cr.call(eb, c) }.join(' | ')} |\n" if eb.any?
  out += "| **PAT (₹ Cr)** | #{cols.map { |c| fmt_cr.call(pat, c) }.join(' | ')} |\n" if pat.any?
  out += "| **ROE (%)** | #{cols.map { |c| fmt_pct.call(roe, c) }.join(' | ')} |\n" if roe.any?
  out += "| **ROCE (%)** | #{cols.map { |c| fmt_pct.call(roce, c) }.join(' | ')} |\n" if roce.any?
  out += "| **Debt / Equity** | #{cols.map { |c| fmt_x.call(de, c) }.join(' | ')} |\n" if de.any?
  out
end

def build_offer_structure_markdown(u)
  os = u["offer_structure"] || {}
  qib = os["qib"] || {}
  nii = os["nii"] || {}
  ret = os["retail"] || {}
  return "" if qib.empty? && nii.empty? && ret.empty?

  rows = []
  rows << "| **QIB (Qualified Institutional Buyers)** | #{qib['quota_text'] || qib['shares'] || 'As per SEBI RHP'} |" unless qib.empty?
  rows << "| **NII (Non-Institutional Investors)** | #{nii['quota_text'] || nii['shares'] || 'As per SEBI RHP'} |" unless nii.empty?
  rows << "| **Retail Individual Investors** | #{ret['quota_text'] || ret['shares'] || 'As per SEBI RHP'} |" unless ret.empty?
  return "" if rows.empty?

  "\n### Offer Structure\n| Investor Category | Allocation / Reservation |\n| :--- | :--- |\n#{rows.join("\n")}\n"
end

dash_json_path = "/src/public/ipo_dashboard_data.json"
dash_data = File.exist?(dash_json_path) ? JSON.parse(File.read(dash_json_path)) : {}
dash_by_norm = {}
%w[open_ipos upcoming_ipos closed_ipos].each do |sec|
  (dash_data[sec] || []).each do |entry|
    [entry["name"], entry["full_name"]].each do |nm|
      k = norm_name(nm)
      dash_by_norm[k] ||= entry unless k.empty?
    end
  end
end

json_path = "/src/bse_scraped_issues_full.json"
json_path = "bse_scraped_issues_full.json" unless File.exist?(json_path)

issues = JSON.parse(File.read(json_path))
puts "Loaded #{issues.size} scraped BSE issues from #{json_path}"

today = Date.today
puts "Today's Date: #{today}"

active_topic_ids = [parent_cat.topic_id].compact

# 1. Sync Live Open IPOs (BSE Public Issue-Book Building + Groww Live Open IPOs)
live_open_merged = []
seen_open_norms = {}
issues.each do |iss|
  nk = norm_name(iss["name"])
  next if nk.empty? || seen_open_norms[nk]
  seen_open_norms[nk] = true
  live_open_merged << iss
end
(dash_data["open_ipos"] || []).each do |op|
  nk = norm_name(op["name"] || op["full_name"])
  next if nk.empty? || seen_open_norms[nk]
  seen_open_norms[nk] = true
  live_open_merged << {
    "name" => op["name"] || op["full_name"],
    "platform" => op["type"] || "Mainboard",
    "start_date" => op["open"],
    "end_date" => op["close"],
    "offer_price" => op["price"],
    "face_value" => op["face_value"],
    "issue_type" => op["issue_type"] || "Book Building",
    "detail_url" => op["bse_url"] || "https://www.bseindia.com/markets/publicissues/ipoissues?id=1&Type=P",
    "symbol" => op["symbol"],
    "issue_period" => op["issue_period"],
    "issue_size_shares" => op["issue_size_shares"] || op["issue_size"],
    "market_lot" => op["lot_size"],
    "registrar" => op["registrar"],
    "prospectus_url" => op["prospectus_url"] || op.dig("sebi", "full_pdf_url"),
    "prospectus_zip_url" => op["prospectus_zip_url"],
    "app_form_url" => op["app_form_url"]
  }
end

live_open_merged.each do |issue|
  name = issue["name"].strip
  u_dash = dash_by_norm[norm_name(name)] || {}
  platform = issue["platform"].presence || u_dash["type"].presence || "MainBoard"
  start_dt_str = issue["start_date"].presence || u_dash["open"].presence || "01-11-2026"
  end_dt_str = issue["end_date"].presence || u_dash["close"].presence || "30-11-2026"
  offer_price = issue["offer_price"].presence || issue["price_band"].presence || "Market Price"
  offer_price_disp = offer_price.to_s.start_with?("₹") || offer_price.casecmp("market price").zero? ? offer_price : "₹#{offer_price}"
  face_val = issue["face_value"].presence || u_dash["face_value"].presence || "10.00"
  face_val_disp = face_val.to_s.start_with?("₹") ? face_val : "₹#{face_val}"
  issue_type = issue["issue_type"].presence || u_dash["issue_type"].presence || "Public Issue"
  detail_url = encode_url(issue["detail_url"].presence || u_dash["bse_url"].presence || "https://www.bseindia.com/markets/publicissues/ipoissues?id=1&Type=P")

  symbol = issue["symbol"].presence || u_dash["symbol"].presence || name.split.first.upcase
  sec_type = issue["security_type"].presence || "Equity"
  issue_period = issue["issue_period"].presence || u_dash["issue_period"].presence || "#{start_dt_str} to #{end_dt_str}"
  shares = issue["issue_size_shares"].presence || u_dash["issue_size_shares"].presence || "Refer Prospectus"
  market_lot = issue["market_lot"].presence || u_dash["lot_size"].presence || "1 Shares"
  market_lot_disp = market_lot.to_s.downcase.include?("share") ? market_lot : "#{market_lot} Shares"
  min_bid_qty = issue["min_bid_qty"].presence || u_dash["min_bid_qty"]
  max_bid_qib = issue["max_bid_qib"].presence || u_dash["max_bid_qib"]
  max_bid_nii = issue["max_bid_nii"].presence || u_dash["max_bid_nii"]
  registrar = (issue["registrar"].presence || u_dash["registrar"].presence || "Refer Offer Document").sub(/\A\d+\.\s*/, "")
  prospectus_url = encode_url(issue["prospectus_url"].presence || u_dash.dig("sebi", "full_pdf_url").presence || detail_url)
  prospectus_zip_url = encode_url(issue["prospectus_zip_url"].presence || u_dash["prospectus_zip_url"])
  app_form_url = encode_url(issue["app_form_url"].presence || detail_url)
  demand_summary = issue["demand_summary"].presence || "Live bidding active on BSE ASBA / Syndicate network."
  overview_txt = u_dash.dig("about", "summary").presence || u_dash["rhp_overview"].presence || issue["notes"].presence ||
                 "#{name} is offering #{sec_type} securities via BSE #{platform} under #{issue_type} framework."

  end_dt = parse_date(end_dt_str)
  is_live = end_dt ? (end_dt >= today) : true
  target_cat_id = is_live ? parent_cat.id : closed_cat.id
  badge = is_live ? "Live on BSE" : "Closed"

  title = "#{name} – BSE #{platform} #{issue_type} Details, Price Band, Schedule & Review"

  extra_bid_rows = ""
  extra_bid_rows += "| **Minimum Bid Quantity** | #{min_bid_qty} |\n" if min_bid_qty.present?
  extra_bid_rows += "| **Maximum Bid Quantity (QIB)** | #{max_bid_qib} |\n" if max_bid_qib.present?
  extra_bid_rows += "| **Maximum Bid Quantity (NII)** | #{max_bid_nii} |\n" if max_bid_nii.present?

  kpi_md = build_kpi_markdown(u_dash)
  struct_md = build_offer_structure_markdown(u_dash)
  obj_rows = (u_dash["objectives"] || []).first(8).map { |o| "| #{o['item']} | #{o['amount_cr']} |" }.join("\n")
  obj_md = obj_rows.present? ? "\n### Use of IPO Proceeds\n| Particulars | Estimated Amount (₹ Cr) |\n| :--- | :--- |\n#{obj_rows}\n" : ""

  doc_list = []
  doc_list << "- [Download Official #{issue_type} Document / Prospectus (BSE Portal)](#{prospectus_url})" if prospectus_url.present?
  doc_list << "- [Download Prospectus & GID Bundle (.zip) (BSE)](#{prospectus_zip_url})" if prospectus_zip_url.present?
  doc_list << "- [Download Official SEBI DRHP / Filing](#{encode_url(u_dash.dig('sebi', 'full_pdf_url') || u_dash.dig('sebi', 'filing_url'))})" if (u_dash.dig('sebi', 'full_pdf_url') || u_dash.dig('sebi', 'filing_url')).present?
  doc_list << "- [Download Official BSE Application Form](#{app_form_url})" if app_form_url.present?

  post_raw = <<~MD
    ### Issue Overview
    | Exchange Platform | Start Date | End Date | Offer Price (₹) | Face Value | Type of Issue | Status |
    | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
    | #{platform} | #{start_dt_str} | #{end_dt_str} | #{offer_price_disp} | #{face_val_disp} | #{issue_type} | #{badge} |

    ---

    ### Security & Bid Parameters
    | Parameter | Value |
    | :--- | :--- |
    | **Symbol** | `#{symbol}` |
    | **Security Type** | #{sec_type} |
    | **Issue Period** | #{issue_period} |
    | **Issue Size – No. of Shares** | #{shares} |
    | **Price Band** | #{offer_price_disp} |
    | **Face Value** | #{face_val_disp} |
    | **Market Lot** | #{market_lot_disp} |
    #{extra_bid_rows}| **Registrar** | #{registrar} |

    ---

    ### Company Overview
    #{overview_txt}
    #{kpi_md}#{obj_md}#{struct_md}
    **BSE Subscription & Bidding Demand:**
    > **Current BSE Demand:** #{demand_summary}

    ---

    ### Offer Documents (DRHP / RHP) & Direct Application
    #{doc_list.join("\n")}

    <div align="center" style="margin: 20px 0;">
      <a href="#{detail_url}" target="_blank" style="display: inline-block; background-color: #2e7d32; color: #ffffff; padding: 12px 24px; font-weight: bold; font-size: 14px; text-decoration: none; border-radius: 4px; box-shadow: 0 2px 4px rgba(0,0,0,0.2);">
        Apply / View on BSE Portal
      </a>
    </div>

    ### Investor Poll
    Should you apply for **#{name}** (#{issue_type})?
    [poll type=regular results=always chartType=bar]
    * Yes, applying via BSE ASBA / Broker
    * Monitoring QIB demand before applying
    * No, skipping this issue / holding cash
    [/poll]
  MD

  issue_tags = ["wisbees", "ipo", (is_live ? "open-ipo" : "closed-ipo")]
  existing = find_topic_for_name([name, u_dash["full_name"]], [parent_cat.id, closed_cat.id])
  if existing
    puts "Updating existing BSE topic ##{existing.id}: #{existing.title} -> Category #{target_cat_id}"
    existing.change_category_to_id(target_cat_id)
    if existing.user_id != admin.id
      existing.update_columns(user_id: admin.id, last_post_user_id: admin.id)
    end
    post = existing.first_post
    if post
      post.update_columns(user_id: admin.id, last_editor_id: admin.id) if post.user_id != admin.id
      post.raw = post_raw
      post.save!
      post.rebake!
    end
    DiscourseTagging.tag_topic_by_names(existing, Guardian.new(admin), issue_tags)
    active_topic_ids << existing.id if is_live
  else
    puts "Creating new BSE topic: #{title} (Category #{target_cat_id})"
    creator = PostCreator.new(
      admin,
      title: title,
      raw: post_raw,
      category: target_cat_id,
      tags: issue_tags,
      skip_validations: true
    )
    post = creator.create
    if post && post.persisted?
      post.rebake!
      DiscourseTagging.tag_topic_by_names(post.topic, Guardian.new(admin), issue_tags) if post.topic
      active_topic_ids << post.topic_id if is_live
      puts "  -> Created topic ##{post.topic_id}"
    else
      puts "  -> Error creating post: #{creator.errors.full_messages.join(', ')}"
    end
  end
end

# 2. Sync Featured Upcoming SEBI-Filed IPOs (all SEBI filings with rich financials)
featured_upcoming = (dash_data["upcoming_ipos"] || []).select do |u|
  sebi = u["sebi"] || {}
  (sebi["filing_url"].to_s.include?("sebi.gov.in") || sebi["full_pdf_url"].to_s.include?("sebi.gov.in")) &&
    (u["financials"] || []).any?
end.first(15)

featured_upcoming.each do |u|
  name = u["name"].to_s.strip
  next if name.empty?
  full_name = u["full_name"].presence || name
  sebi = u["sebi"] || {}
  about = u["about"] || {}

  fin_rows = (u["financials"] || []).map do |f|
    y = f["yearly"] || {}
    "| **#{f['metric']}** | #{y['2024'] || '—'} | #{y['2025'] || '—'} | #{y['2026'] || '—'} |"
  end.join("\n")

  obj_rows = (u["objectives"] || []).first(8).map do |o|
    "| #{o['item']} | #{o['amount_cr']} |"
  end.join("\n")

  pros_md = (u["strengths"] || []).first(6).map { |p| "- #{p}" }.join("\n")
  cons_md = (u["risks"] || []).first(6).map { |c| "- #{c}" }.join("\n")

  doc_links = []
  doc_links << "- [View Official SEBI Public Issue Filing Page](#{encode_url(sebi['filing_url'])})" if sebi["filing_url"].present?
  doc_links << "- [Download Official Full DRHP / UDRHP PDF (SEBI)](#{encode_url(sebi['full_pdf_url'])})" if sebi["full_pdf_url"].present?
  doc_links << "- [Download Official Abridged Prospectus PDF (SEBI)](#{encode_url(sebi['abridged_pdf_url'])})" if sebi["abridged_pdf_url"].present?
  doc_links << "- [Download RHP / GID Bundle (.zip) (BSE)](#{encode_url(u['prospectus_zip_url'])})" if u["prospectus_zip_url"].present?

  bse_apply_href = encode_url(u["bse_url"].presence || "https://www.bseindia.com/markets/publicissues/ipoissues?id=1&Type=P")
  kpi_md = build_kpi_markdown(u)
  struct_md = build_offer_structure_markdown(u)

  title = "#{full_name} – Upcoming Mainboard IPO, Financials, SEBI DRHP & Review"

  post_raw = <<~MD
    ### Issue Overview
    | Company | Platform | Issue Status | Price Band | Lot Size | Face Value | Registrar |
    | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
    | #{full_name} | #{u['type'] || 'Mainboard'} | Upcoming (SEBI Filed) | #{u['price'] || 'TBA'} | #{u['lot_size'] || 'TBA'} | #{u['face_value'] || '—'} | #{u['registrar'] || 'TBA'} |

    #{about['summary'].present? ? "\n### Company Overview\n#{about['summary']}\n#{about['founded'].present? ? "- **Founded:** #{about['founded']}\n" : ""}#{about['managing_director'].present? ? "- **Managing Director:** #{about['managing_director']}\n" : ""}" : ""}

    #{kpi_md.present? ? kpi_md : (fin_rows.present? ? "\n### Company Financial Performance (₹ Crores)\n| Financial Metric | FY 2024 | FY 2025 | FY 2026 |\n| :--- | :--- | :--- | :--- |\n#{fin_rows}\n" : "")}

    #{obj_rows.present? ? "\n### Use of IPO Proceeds (Objects of the Issue)\n| Particulars | Estimated Amount (₹ Cr) |\n| :--- | :--- |\n#{obj_rows}\n" : ""}

    #{struct_md}

    #{pros_md.present? ? "\n### Key Strengths\n#{pros_md}\n" : ""}

    #{cons_md.present? ? "\n### Key Risks\n#{cons_md}\n" : ""}

    #{u['lead_managers'].present? ? "\n### Book Running Lead Managers\n#{u['lead_managers']}\n" : ""}

    ---

    ### Official DRHP / SEBI Offer Documents
    #{doc_links.join("\n")}

    <div align="center" style="margin: 20px 0;">
      <a href="#{bse_apply_href}" target="_blank" style="display: inline-block; background-color: #2e7d32; color: #ffffff; padding: 12px 24px; font-weight: bold; font-size: 14px; text-decoration: none; border-radius: 4px; box-shadow: 0 2px 4px rgba(0,0,0,0.2);">
        Apply / Track on BSE IPO Watch
      </a>
    </div>

    ### Investor Poll
    Will you apply for the **#{name}** IPO once bidding opens on BSE/NSE?
    [poll type=regular results=always chartType=bar]
    * Yes, applying when bidding opens
    * Monitoring anchor & QIB demand first
    * No, skipping after reviewing financials
    [/poll]
  MD

  upcoming_tags = ["wisbees", "ipo", "upcoming-ipo"]
  existing = find_topic_for_name([full_name, name], [parent_cat.id, closed_cat.id])
  if existing
    puts "Updating upcoming SEBI IPO topic ##{existing.id}: #{existing.title}"
    existing.change_category_to_id(parent_cat.id)
    existing.update_columns(user_id: admin.id, last_post_user_id: admin.id) if existing.user_id != admin.id
    post = existing.first_post
    if post
      post.update_columns(user_id: admin.id, last_editor_id: admin.id) if post.user_id != admin.id
      post.raw = post_raw
      post.save!
      post.rebake!
    end
    DiscourseTagging.tag_topic_by_names(existing, Guardian.new(admin), upcoming_tags)
    active_topic_ids << existing.id
  else
    puts "Creating upcoming SEBI IPO topic: #{title}"
    creator = PostCreator.new(
      admin,
      title: title,
      raw: post_raw,
      category: parent_cat.id,
      tags: upcoming_tags,
      skip_validations: true
    )
    post = creator.create
    if post && post.persisted?
      post.rebake!
      DiscourseTagging.tag_topic_by_names(post.topic, Guardian.new(admin), upcoming_tags) if post.topic
      active_topic_ids << post.topic_id
      puts "  -> Created upcoming topic ##{post.topic_id}"
    end
  end
end

# 2B. Sync balanced Mainboard + SME Book-Building Closed IPOs with Verified RHP Extraction -> Closed & Past IPOs Category (#{closed_cat.id})
bb_closed_all_kpi = (dash_data["closed_ipos"] || []).select do |u|
  u["is_book_building"] == true && (u["kpi_metrics"] || {}).any?
end
bb_mb_topics = bb_closed_all_kpi.select { |u| u["type"].to_s.casecmp("Mainboard").zero? }.first(12)
bb_sme_topics = bb_closed_all_kpi.select { |u| u["type"].to_s.casecmp("SME").zero? }.first(12)
bb_closed_enriched = bb_mb_topics + bb_sme_topics

bb_closed_enriched.each do |u|
  name = u["name"].to_s.strip
  next if name.empty?
  full_name = u["full_name"].presence || name
  sebi = u["sebi"] || {}
  about = u["about"] || {}

  extra_bid_rows = ""
  extra_bid_rows += "| **Minimum Bid Quantity** | #{u['min_bid_qty']} |\n" if u["min_bid_qty"].present?
  extra_bid_rows += "| **Maximum Bid Quantity (QIB)** | #{u['max_bid_qib']} |\n" if u["max_bid_qib"].present?
  extra_bid_rows += "| **Maximum Bid Quantity (NII)** | #{u['max_bid_nii']} |\n" if u["max_bid_nii"].present?

  kpi_md = build_kpi_markdown(u)
  struct_md = build_offer_structure_markdown(u)
  obj_rows = (u["objectives"] || []).first(8).map { |o| "| #{o['item']} | #{o['amount_cr']} |" }.join("\n")
  obj_md = obj_rows.present? ? "\n### Use of IPO Proceeds (Objects of the Issue)\n| Particulars | Estimated Amount (₹ Cr) |\n| :--- | :--- |\n#{obj_rows}\n" : ""

  doc_links = []
  doc_links << "- [Download Official RHP / Prospectus & GID Bundle (.zip) (BSE)](#{encode_url(u['prospectus_zip_url'])})" if u["prospectus_zip_url"].present?
  doc_links << "- [Download Official Full DRHP / RHP PDF (SEBI)](#{encode_url(sebi['full_pdf_url'])})" if sebi["full_pdf_url"].present?
  doc_links << "- [View Official SEBI Filing Page](#{encode_url(sebi['filing_url'])})" if sebi["filing_url"].present?
  doc_links << "- [View BSE Addendum Notice](#{encode_url(u['addendum_url'])})" if u["addendum_url"].present?
  doc_links << "- [View BSE Corrigendum Notice](#{encode_url(u['corrigendum_url'])})" if u["corrigendum_url"].present?
  doc_links << "- [Download Official BSE ASBA Application Form](#{encode_url(u['app_form_url'])})" if u["app_form_url"].present?
  doc_links << "- [Check Allotment Status (Registrar Portal)](#{encode_url(u['rta_link'])})" if u["rta_link"].present?

  bse_href = encode_url(u["bse_url"].presence || "https://www.bseindia.com/markets/publicissues/ipoissues?id=2&Type=P")
  overview_txt = about["summary"].presence || u["rhp_overview"].presence || "#{full_name} #{u['type']} Book Building IPO."

  title = "#{name} – BSE #{u['type'] || 'SME'} Book Building IPO RHP KPIs, Offer Structure & Review"

  post_raw = <<~MD
    ### Issue Overview
    | Exchange Platform | Start Date | End Date | Price Band | Face Value | Type of Issue | Status |
    | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
    | #{u['type'] || 'Mainboard'} | #{u['open'] || '—'} | #{u['close'] || '—'} | #{u['price'] || '—'} | #{u['face_value'] || '—'} | Book Building IPO | #{u['status'] || 'CLOSED'} |

    ---

    ### Security & Bid Parameters
    | Parameter | Value |
    | :--- | :--- |
    | **Symbol** | `#{u['symbol'].presence || 'TBA'}` |
    | **Issue Period** | #{u['issue_period'].presence || "#{u['open']} to #{u['close']}"} |
    | **Issue Size – No. of Shares** | #{u['issue_size_shares'].presence || u['issue_size'].presence || 'Refer RHP'} |
    | **Price Band** | #{u['price'] || '—'} |
    | **Face Value** | #{u['face_value'] || '—'} |
    | **Market Lot** | #{u['lot_size'] || 'TBA'} |
    #{extra_bid_rows}| **Registrar** | #{u['registrar'] || 'Refer RHP'} |

    ---

    ### Company Overview
    #{overview_txt}
    #{kpi_md}#{obj_md}#{struct_md}
    ---

    ### Offer Documents (RHP / DRHP) & Exchange Links
    #{doc_links.join("\n")}

    <div align="center" style="margin: 20px 0;">
      <a href="#{bse_href}" target="_blank" style="display: inline-block; background-color: #2e7d32; color: #ffffff; padding: 12px 24px; font-weight: bold; font-size: 14px; text-decoration: none; border-radius: 4px; box-shadow: 0 2px 4px rgba(0,0,0,0.2);">
        Apply / View on BSE Portal
      </a>
    </div>

    ### Investor Poll
    How do you rate **#{name}** based on its RHP KPIs &amp; Valuation?
    [poll type=regular results=always chartType=bar]
    * Apply / Strong fundamentals
    * Neutral / Hold for post-listing performance
    * Avoid / Overvalued
    [/poll]
  MD

  closed_tags = ["wisbees", "ipo", "closed-ipo"]
  existing = find_topic_for_name([name, full_name], [closed_cat.id, parent_cat.id])
  if existing
    puts "Updating Closed BB RHP topic ##{existing.id}: #{existing.title}"
    existing.change_category_to_id(closed_cat.id)
    existing.update_columns(user_id: admin.id, last_post_user_id: admin.id) if existing.user_id != admin.id
    post = existing.first_post
    if post
      post.update_columns(user_id: admin.id, last_editor_id: admin.id) if post.user_id != admin.id
      post.raw = post_raw
      post.save!
      post.rebake!
    end
    DiscourseTagging.tag_topic_by_names(existing, Guardian.new(admin), closed_tags)
  else
    puts "Creating Closed BB RHP topic: #{title} (Category #{closed_cat.id})"
    creator = PostCreator.new(
      admin,
      title: title,
      raw: post_raw,
      category: closed_cat.id,
      tags: closed_tags,
      skip_validations: true
    )
    post = creator.create
    if post && post.persisted?
      post.rebake!
      DiscourseTagging.tag_topic_by_names(post.topic, Guardian.new(admin), closed_tags) if post.topic
      puts "  -> Created Closed BB RHP topic ##{post.topic_id}"
    end
  end
end

# 2C. Sync AMFI Live Mutual Fund NFOs (https://www.amfiindia.com/new-fund-offer)
amfi_nfos = dash_data["nfos"] || []
puts "Syncing #{amfi_nfos.size} AMFI Mutual Fund NFOs..."

amfi_nfos.each do |nfo|
  scheme_name = nfo["name"].to_s.strip
  next if scheme_name.empty?
  amc = nfo["amc"].presence || "AMFI Registered AMC"
  scheme_id = nfo["scheme_id"].to_s.strip
  nfo_status = nfo["status"].to_s.upcase
  is_nfo_live = nfo_status != "CLOSED"
  target_cat_id = is_nfo_live ? parent_cat.id : closed_cat.id
  nfo_badge = is_nfo_live ? "Open on AMFI" : "Closed"
  nfo_tags = ["wisbees", "nfo", (is_nfo_live ? "open-nfo" : "closed-nfo")]

  local_sid = nfo["local_sid_url"].presence || (File.exist?("/src/public/nfo-docs/#{scheme_id}.pdf") ? "/nfo-docs/#{scheme_id}.pdf" : encode_url(nfo["sid_url"]))
  wisbees_nfo_url = "/?nfo=#{scheme_id}"
  nfo_badge = is_nfo_live ? "Open NFO" : "Closed"

  doc_links = []
  doc_links << "- [Open Interactive NFO Dossier & SID Reader on WisBees](#{wisbees_nfo_url})"
  doc_links << "- [Download Scheme Information Document (SID PDF)](#{local_sid})" if local_sid.present?

  title = "#{scheme_name} – Mutual Fund NFO Details, SID PDF & Review"

  post_raw = <<~MD
    ### NFO Overview (WisBees Mutual Fund Tracker)
    | AMC / Mutual Fund | Scheme Type | Launch Date | Closing Date | Offer Price | Minimum Subscription | Status |
    | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
    | #{amc} | #{nfo['scheme_type'] || 'Mutual Fund NFO'} | #{nfo['launch_date'] || 'TBA'} | #{nfo['closure_date'] || 'TBA'} | #{nfo['offer_price'] || '₹10'} | #{nfo['min_investment'] || 'Refer SID'} | #{nfo_badge} |

    ---

    ### Scheme Parameters & Investment Structure
    | Parameter | Details |
    | :--- | :--- |
    | **Scheme Name** | #{scheme_name} |
    | **Asset Management Company (AMC)** | #{amc} |
    | **Scheme Category** | #{nfo['scheme_category'] || 'Mutual Fund Scheme'} |
    | **Scheme ID** | `#{scheme_id}` |
    | **NFO Launch Date** | #{nfo['launch_date'] || 'TBA'} |
    | **Earliest Closure Date** | #{nfo['earliest_closure'].presence || '—'} |
    | **NFO Closure Date** | #{nfo['closure_date'] || 'TBA'} |
    | **Exit / Load Structure** | #{nfo['exit_load'].presence || 'Refer SID'} |

    ---

    ### Investment Objective
    #{nfo['objective'].presence || "#{scheme_name} launched by #{amc} under #{nfo['scheme_category']}."}

    ---

    ### Scheme Information Document (SID) & WisBees NFO Page
    #{doc_links.join("\n")}

    <div align="center" style="margin: 20px 0;">
      <a href="#{wisbees_nfo_url}" style="display: inline-block; background-color: #0f766e; color: #ffffff; padding: 12px 24px; font-weight: bold; font-size: 14px; text-decoration: none; border-radius: 6px;">
        View Full NFO Dossier &amp; SID Reader on WisBees
      </a>
    </div>

    ### Investor Poll
    Should investors subscribe to the **#{scheme_name}** NFO?
    [poll type=regular results=always chartType=bar]
    * Yes, strong long-term thematic / portfolio fit
    * Wait for post-NFO track record &amp; NAV performance
    * No, skipping this NFO / prefer existing funds
    [/poll]
  MD

  existing = find_topic_for_name(scheme_name, [parent_cat.id, closed_cat.id])
  if existing
    puts "Updating AMFI NFO topic ##{existing.id}: #{existing.title} -> Category #{target_cat_id}"
    existing.change_category_to_id(target_cat_id)
    existing.update_columns(user_id: admin.id, last_post_user_id: admin.id) if existing.user_id != admin.id
    post = existing.first_post
    if post
      post.update_columns(user_id: admin.id, last_editor_id: admin.id) if post.user_id != admin.id
      post.raw = post_raw
      post.save!
      post.rebake!
    end
    DiscourseTagging.tag_topic_by_names(existing, Guardian.new(admin), nfo_tags)
    active_topic_ids << existing.id if is_nfo_live
  else
    puts "Creating AMFI NFO topic: #{title} (Category #{target_cat_id})"
    creator = PostCreator.new(
      admin,
      title: title,
      raw: post_raw,
      category: target_cat_id,
      tags: nfo_tags,
      skip_validations: true
    )
    post = creator.create
    if post && post.persisted?
      post.rebake!
      DiscourseTagging.tag_topic_by_names(post.topic, Guardian.new(admin), nfo_tags) if post.topic
      active_topic_ids << post.topic_id if is_nfo_live
      puts "  -> Created NFO topic ##{post.topic_id}"
    end
  end
end

# 3. Move any expired topics in parent_cat that are no longer live/featured to closed_cat
parent_cat.topics.where(deleted_at: nil, pinned_at: nil).where.not(id: (active_topic_ids + skip_about_topic_ids).uniq).find_each do |expired|
  next if expired.title.start_with?("About the ")
  puts "Moving expired topic ##{expired.id} (#{expired.title}) to Closed & Past IPOs (#{closed_cat.id})"
  expired.change_category_to_id(closed_cat.id)
  if expired.title.match?(/\b(nfo|index fund|mutual fund|etf|fixed maturity plan)\b/i)
    DiscourseTagging.tag_topic_by_names(expired, Guardian.new(admin), ["wisbees", "nfo", "closed-nfo"])
  else
    DiscourseTagging.tag_topic_by_names(expired, Guardian.new(admin), ["wisbees", "ipo", "closed-ipo"])
  end
end

# 3B. Ensure every IPO / NFO topic in Closed & Past IPOs (Cat 12) carries proper tags (skipping About)
closed_cat.topics.where(archetype: "regular", deleted_at: nil).where.not(id: skip_about_topic_ids).find_each do |ct|
  next if ct.title.start_with?("About the ")
  if ct.title.match?(/\b(nfo|index fund|mutual fund|etf|fixed maturity plan)\b/i)
    DiscourseTagging.tag_topic_by_names(ct, Guardian.new(admin), ["wisbees", "nfo", "closed-nfo"])
  else
    DiscourseTagging.tag_topic_by_names(ct, Guardian.new(admin), ["wisbees", "ipo", "closed-ipo"])
  end
end

# 3C. Upsert public Left Sidebar "IPO Filters" & "NFO Filters" sections
tag_ipo.reload
tag_open.reload
tag_upcoming.reload
tag_closed.reload
tag_nfo.reload
tag_open_nfo.reload
tag_closed_nfo.reload

def upsert_sidebar_section(title_str, desired_links)
  sec = SidebarSection.find_or_initialize_by(title: title_str, user_id: Discourse.system_user.id)
  sec.public = true
  sec.section_type = nil

  current_links = if sec.persisted?
    sec.sidebar_section_links.includes(:linkable).order(:position).map { |l| [l.linkable&.name, l.linkable&.value, l.linkable&.icon] }
  else
    []
  end
  target_sig = desired_links.map { |l| [l[:name], l[:value], l[:icon]] }

  if !sec.persisted? || current_links != target_sig
    sec.save! unless sec.persisted?
    sec.sidebar_section_links.includes(:linkable).each do |ssl|
      url_rec = ssl.linkable
      ssl.destroy!
      url_rec&.destroy! if url_rec && SidebarSectionLink.where(linkable: url_rec).none?
    end
    sec.reload
    sec.sidebar_urls_attributes = desired_links.map { |l| l.merge(segment: :primary) }
    sec.save!
    puts "SidebarSection '#{title_str}' synced with #{desired_links.size} links."
  end
end

upsert_sidebar_section("IPO Filters", [
  { name: "All IPOs",      value: "/tag/#{tag_ipo.slug}/#{tag_ipo.id}",           icon: "layer-group" },
  { name: "Open IPOs",     value: "/tag/#{tag_open.slug}/#{tag_open.id}",         icon: "far-circle-dot" },
  { name: "Upcoming IPOs", value: "/tag/#{tag_upcoming.slug}/#{tag_upcoming.id}", icon: "clock" },
  { name: "Closed IPOs",   value: "/tag/#{tag_closed.slug}/#{tag_closed.id}",     icon: "box-archive" }
])

upsert_sidebar_section("NFO Filters", [
  { name: "All NFOs",    value: "/tag/#{tag_nfo.slug}/#{tag_nfo.id}",               icon: "layer-group" },
  { name: "Open NFOs",   value: "/tag/#{tag_open_nfo.slug}/#{tag_open_nfo.id}",     icon: "far-circle-dot" },
  { name: "Closed NFOs", value: "/tag/#{tag_closed_nfo.slug}/#{tag_closed_nfo.id}", icon: "box-archive" }
])

desired_cats = [parent_cat.id, closed_cat.id, 7, 4, 8, 2].uniq.select { |cid| Category.exists?(id: cid) }.join("|")
SiteSetting.default_navigation_menu_categories = desired_cats unless SiteSetting.default_navigation_menu_categories == desired_cats
SiteSetting.default_navigation_menu_tags = "wisbees" unless SiteSetting.default_navigation_menu_tags == "wisbees"

MessageBus.publish("/refresh-sidebar-sections", nil)
Site.clear_anon_cache!

# 4. Enrich /src/public/ipo_dashboard_data.json with matched Discourse topic URLs & canonical tag filter routes
if File.exist?(dash_json_path)
  dash = JSON.parse(File.read(dash_json_path))
  dash["tag_urls"] = {
    "all" => "/tag/#{tag_ipo.slug}/#{tag_ipo.id}",
    "open" => "/tag/#{tag_open.slug}/#{tag_open.id}",
    "upcoming" => "/tag/#{tag_upcoming.slug}/#{tag_upcoming.id}",
    "closed" => "/tag/#{tag_closed.slug}/#{tag_closed.id}",
    "nfo_all" => "/tag/#{tag_nfo.slug}/#{tag_nfo.id}",
    "nfo_open" => "/tag/#{tag_open_nfo.slug}/#{tag_open_nfo.id}",
    "nfo_closed" => "/tag/#{tag_closed_nfo.slug}/#{tag_closed_nfo.id}"
  }

  topic_rows = Topic.where(category_id: [parent_cat.id, closed_cat.id], deleted_at: nil, archetype: "regular")
                    .where.not(id: skip_about_topic_ids)
                    .order(:id)
                    .pluck(:id, :title, :category_id)
                    .reject { |(_id, ttl, _cid)| ttl.to_s.start_with?("About the ") }
                    .map { |tid, ttl, cid| { id: tid, cid: cid, title_down: ttl.to_s.downcase, norm: norm_name(ttl) } }

  match_topic_id = lambda do |names, pref_cat_id|
    cands = Array(names).map { |x| x.to_s.strip }.reject(&:empty?).uniq
    return nil if cands.empty?
    ordered_rows = topic_rows.sort_by { |r| [r[:cid] == pref_cat_id ? 0 : 1, r[:id]] }
    cands.each do |clean|
      cl = clean.downcase
      base = clean.sub(/\s+(limited|ltd\.?)\z/i, "").strip
      bl = base.downcase
      alt1 = base.gsub("&", "and").downcase
      alt2 = base.gsub(/\band\b/i, "&").downcase
      hit = ordered_rows.find { |r| r[:title_down].include?(cl) } ||
            (bl.length >= 4 ? ordered_rows.find { |r| r[:title_down].include?(bl) } : nil) ||
            (alt1 != bl && alt1.length >= 4 ? ordered_rows.find { |r| r[:title_down].include?(alt1) } : nil) ||
            (alt2 != bl && alt2.length >= 4 ? ordered_rows.find { |r| r[:title_down].include?(alt2) } : nil)
      return hit[:id] if hit
    end
    norms = cands.map { |c| norm_name(c) }.select { |nk| nk.length >= 5 }.uniq
    return nil if norms.empty?
    hit = ordered_rows.find { |r| norms.any? { |nk| r[:norm].start_with?(nk) || r[:norm].include?(nk) } }
    hit ? hit[:id] : nil
  end

  (dash["open_ipos"] || []).each do |row|
    tid = match_topic_id.call([row["name"], row["full_name"]], parent_cat.id)
    row["topic_url"] = tid ? "/t/#{tid}" : ""
    row["link"] = tid ? "/t/#{tid}" : (row["bse_url"].presence || "/c/ipo-nfo/5")
  end
  (dash["closed_ipos"] || []).each do |row|
    tid = match_topic_id.call([row["name"], row["full_name"]], closed_cat.id)
    row["topic_url"] = tid ? "/t/#{tid}" : ""
    row["link"] = tid ? "/t/#{tid}" : (row["link"].presence || "/c/ipo-nfo/closed-past-ipos/12")
  end
  (dash["upcoming_ipos"] || []).each do |row|
    tid = match_topic_id.call([row["full_name"], row["name"]], parent_cat.id)
    row["topic_url"] = tid ? "/t/#{tid}" : ""
    row["link"] = tid ? "/t/#{tid}" : "#dossier=#{row['slug']}"
  end
  (dash["nfos"] || []).each do |row|
    tid = match_topic_id.call([row["name"]], parent_cat.id)
    row["topic_url"] = tid ? "/t/#{tid}" : ""
    row["link"] = tid ? "/t/#{tid}" : (row["amfi_url"].presence || "/c/ipo-nfo/5#wb-view--nfo")
  end
  File.write(dash_json_path, JSON.pretty_generate(dash))
  puts "Enriched #{dash_json_path} with Discourse topic_url and tag_urls references!"
end

puts "\nSync complete!"
puts "Active IPO & NFO (cat 5) topics: #{parent_cat.topics.where(archetype: 'regular', deleted_at: nil).count}"
puts "Closed & Past IPOs (cat #{closed_cat.id}) topics: #{closed_cat.topics.where(archetype: 'regular', deleted_at: nil).count}"
puts "Tag counts -> ipo=#{tag_ipo.topics.where(deleted_at: nil).count}, open-ipo=#{tag_open.topics.where(deleted_at: nil).count}, upcoming-ipo=#{tag_upcoming.topics.where(deleted_at: nil).count}, closed-ipo=#{tag_closed.topics.where(deleted_at: nil).count}, nfo=#{tag_nfo.topics.where(deleted_at: nil).count}, open-nfo=#{tag_open_nfo.topics.where(deleted_at: nil).count}, closed-nfo=#{tag_closed_nfo.topics.where(deleted_at: nil).count}"
