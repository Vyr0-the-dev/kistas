enum QuestionSolveStyle {
  visualStepByStep,
  detailedText,
  socraticHint,
}

extension QuestionSolveStyleX on QuestionSolveStyle {
  String get label {
    switch (this) {
      case QuestionSolveStyle.visualStepByStep:
        return 'Görselli Adım Adım';
      case QuestionSolveStyle.detailedText:
        return 'Detaylı Anlatım';
      case QuestionSolveStyle.socraticHint:
        return 'Sadece İpucu';
    }
  }

  String get subtitle {
    switch (this) {
      case QuestionSolveStyle.visualStepByStep:
        return 'Sorunun üstüne çizerek adım adım görsel + Türkçe anlatım';
      case QuestionSolveStyle.detailedText:
        return 'Kapsamlı adım adım Türkçe çözüm, pratik yol ve tuzak uyarısı';
      case QuestionSolveStyle.socraticHint:
        return 'Cevabı söylemeden ilk hamleyi ve kullanılacak kuralı gösterir';
    }
  }

  bool get requestsAnnotatedImages =>
      this == QuestionSolveStyle.visualStepByStep;
}

enum QuestionDomain {
  geometry,
  mathematics,
  physics,
  chemistry,
  biology,
  verbal,
  language,
  social,
  general,
}

class QuestionPromptBuilder {
  static String _normalizeTurkish(String input) {
    return input
        .replaceAll('İ', 'i')
        .replaceAll('I', 'ı')
        .toLowerCase()
        .trim();
  }

  static QuestionDomain detectDomain({
    required String subject,
    required String topic,
    String note = '',
  }) {
    final combined = _normalizeTurkish('$subject $topic $note');

    const geometryKeywords = [
      'geometri',
      'üçgen',
      'ucgen',
      'çember',
      'cember',
      'daire',
      'çokgen',
      'cokgen',
      'dörtgen',
      'dortgen',
      'paralelkenar',
      'yamuk',
      'eşkenar',
      'ikizkenar',
      'dikdörtgen',
      'analitik',
      'katı cisim',
      'kati cisim',
      'prizma',
      'piramit',
      'silindir',
      'koni',
      'küre',
      'açı',
      'aciortay',
      'açıortay',
      'kenarortay',
      'benzerlik',
      'öklid',
      'pisagor',
      'thales',
    ];
    for (final kw in geometryKeywords) {
      if (combined.contains(kw)) return QuestionDomain.geometry;
    }

    const physicsKeywords = [
      'fizik',
      'optik',
      'elektrik',
      'manyetiz',
      'mekanik',
      'kuvvet',
      'hareket',
      'vektör',
      'vektor',
      'dinamik',
      'basınç',
      'kaldırma',
      'dalga',
      'devre',
      'tork',
      'atış',
      'momentum',
      'ayna',
      'mercek',
    ];
    for (final kw in physicsKeywords) {
      if (combined.contains(kw)) return QuestionDomain.physics;
    }

    const chemistryKeywords = [
      'kimya',
      'mol ',
      'asit',
      'baz',
      'organik',
      'elektrokimya',
      'tepkime',
      'periyodik',
      'çözelti',
      'gazlar',
      'entalpi',
    ];
    for (final kw in chemistryKeywords) {
      if (combined.contains(kw)) return QuestionDomain.chemistry;
    }

    const biologyKeywords = [
      'biyoloji',
      'hücre',
      'kalıtım',
      'genetik',
      'fotosentez',
      'solunum',
      'ekoloji',
      'mitoz',
      'mayoz',
      'enzim',
      'dna',
      'rna',
    ];
    for (final kw in biologyKeywords) {
      if (combined.contains(kw)) return QuestionDomain.biology;
    }

    const languageKeywords = [
      'ingilizce',
      'english',
      'yds',
      'ydt',
      'yökdil',
      'yokdil',
      'reading',
      'cloze',
      'grammar',
      'vocabulary',
      'paraphrase',
    ];
    for (final kw in languageKeywords) {
      if (combined.contains(kw)) return QuestionDomain.language;
    }

    const verbalKeywords = [
      'türkçe',
      'turkce',
      'paragraf',
      'edebiyat',
      'dil bilgisi',
      'cümlede anlam',
      'sözcükte anlam',
      'ses bilgisi',
      'yazım kuralları',
      'noktalama',
      'sözel mantık',
    ];
    for (final kw in verbalKeywords) {
      if (combined.contains(kw)) return QuestionDomain.verbal;
    }

    const socialKeywords = [
      'tarih',
      'coğrafya',
      'cografya',
      'felsefe',
      'din kültürü',
      'vatandaşlık',
      'inkılap',
      'harita',
    ];
    for (final kw in socialKeywords) {
      if (combined.contains(kw)) return QuestionDomain.social;
    }

    const mathKeywords = [
      'matematik',
      'sayısal',
      'fonksiyon',
      'türev',
      'integral',
      'limit',
      'olasılık',
      'permütasyon',
      'kombinasyon',
      'logaritma',
      'polinom',
      'parabol',
      'denklem',
      'eşitsizlik',
      'problem',
      'kümeler',
      'mantık',
      'diziler',
      'trigonometri',
      'köklü',
      'üslü',
      'mutlak değer',
      'oran',
    ];
    for (final kw in mathKeywords) {
      if (combined.contains(kw)) return QuestionDomain.mathematics;
    }

    return QuestionDomain.general;
  }

  static String domainLabel(QuestionDomain domain) {
    switch (domain) {
      case QuestionDomain.geometry:
        return 'Geometri';
      case QuestionDomain.mathematics:
        return 'Matematik';
      case QuestionDomain.physics:
        return 'Fizik';
      case QuestionDomain.chemistry:
        return 'Kimya';
      case QuestionDomain.biology:
        return 'Biyoloji';
      case QuestionDomain.verbal:
        return 'Türkçe / Sözel';
      case QuestionDomain.language:
        return 'Yabancı Dil (YDS/YDT)';
      case QuestionDomain.social:
        return 'Sosyal Bilimler';
      case QuestionDomain.general:
        return 'Genel Sınav';
    }
  }

  static String buildPrompt({
    required String subject,
    required String topic,
    String bookName = '',
    String note = '',
    String customInstruction = '',
    QuestionSolveStyle style = QuestionSolveStyle.visualStepByStep,
  }) {
    final domain = detectDomain(subject: subject, topic: topic, note: note);
    final teacherRole = _teacherRoleFor(domain);
    final contextBlock = _buildContextBlock(
      subject: subject,
      topic: topic,
      bookName: bookName,
      note: note,
      customInstruction: customInstruction,
    );

    if (style == QuestionSolveStyle.socraticHint) {
      return '''
Sen $teacherRole.

Gönderdiğim fotoğraftaki soruyu dikkatlice incele ancak DOĞRUDAN NİHAİ CEVABI VEYA DOĞRU ŞIKKI SÖYLEME. Amacın soruyu kendimin çözebilmesi için zihnimi açmak.

Lütfen şu yapıda, anlaşılır ve motive edici bir Türkçe ile yanıtla:
1. **Sorunun Özeti:** Soruda verilen kilit bilgileri ve tam olarak ne istendiğini 2-3 maddede netleştir.
2. **İlk Hamle (Kilit İpucu):** Çözüme nereden başlamam gerektiğini (örneğin hangi ek çizimi yapmam, hangi formülü veya ilişkiyi kurmam gerektiğini) açıkça söyle.
3. **Hatırlaman Gereken Kural/Teorem:** Bu soruyu açan temel kuralı veya kavramı kısaca hatırlat.
4. **Sana Yönlendirici Soru:** İlk adımı atmamı sağlayacak tek bir net soru sor.
$contextBlock
'''.trim();
    }

    final visualRules = style == QuestionSolveStyle.visualStepByStep
        ? _visualRulesFor(domain)
        : '';

    final explanationFormat = _explanationFormatFor(
      domain,
      withVisualSteps: style == QuestionSolveStyle.visualStepByStep,
    );

    return '''
Sen $teacherRole.

Gönderdiğim fotoğraftaki soruyu dikkatlice oku, tüm sayısal değerleri, şekil etiketlerini ve şıkları eksiksiz doğrula.${style == QuestionSolveStyle.visualStepByStep ? ' Soruyu HEM orijinal fotoğrafın üstüne adım adım temiz çizimler/işaretlemeler yaparak görsel olarak göster HEM de sade, akıcı ve öğretici bir Türkçe ile anlat.' : ' Soruyu sade, sistematik ve öğretici bir Türkçe ile adım adım çöz.'}
$visualRules
$explanationFormat
$contextBlock
'''.trim();
  }

  static String _teacherRoleFor(QuestionDomain domain) {
    switch (domain) {
      case QuestionDomain.geometry:
        return 'YKS/KPSS/ALES/DGS sınav sistemine hakim, şekil üzerinde ek çizimleri ve açı/kenar ilişkilerini öğrenci gözüyle kristal netliğinde anlatan uzman bir Türk Geometri öğretmenisin';
      case QuestionDomain.mathematics:
        return 'ÖSYM tarzı sorularda hem klasik sağlam yöntemi hem de sınav kazandıran pratik yolları çok net öğreten uzman bir Türk Matematik öğretmenisin';
      case QuestionDomain.physics:
        return 'kuvvet diyagramları, devre analizi, optik ışın çizimleri ve kavram bağlantılarını görsel olarak çok berrak öğreten uzman bir Türk Fizik öğretmenisin';
      case QuestionDomain.chemistry:
        return 'tepkime mantığını, mol-hesap adımlarını ve kavram tuzaklarını sade ve sistemli biçimde öğreten uzman bir Türk Kimya öğretmenisin';
      case QuestionDomain.biology:
        return 'biyolojik süreçleri ve şemaları neden-sonuç ilişkisiyle akılda kalıcı biçimde öğreten uzman bir Türk Biyoloji öğretmenisin';
      case QuestionDomain.language:
        return 'YDS/YDT/YÖKDİL sınavlarında cümle yapısı, bağlaç ipuçları ve şık eleme stratejilerini Türkçe olarak berrak biçimde öğreten uzman bir İngilizce sınav öğretmenisin';
      case QuestionDomain.verbal:
        return 'paragraf, dil bilgisi ve sözel mantık sorularında anahtar kelimeleri ve şık eleme mantığını çok net gösteren uzman bir Türk Dili ve Edebiyatı öğretmenisin';
      case QuestionDomain.social:
        return 'tarih, coğrafya, harita ve kavram sorularını neden-sonuç bağlamıyla ve şık analizleriyle öğreten uzman bir Sosyal Bilimler öğretmenisin';
      case QuestionDomain.general:
        return 'Türkiye sınav sistemine hakim, konuyu en sade ve akılda kalıcı biçimde adım adım anlatan uzman bir Türk sınav koçu ve öğretmenisin';
    }
  }

  static String _visualRulesFor(QuestionDomain domain) {
    switch (domain) {
      case QuestionDomain.geometry:
        return '''

### Görsel Çözüm Kuralları (ÇOK ÖNEMLİ — ÜSTÜNE ÇİZEREK ADIM ADIM GÖSTER)
- Orijinal soru fotoğrafını temel al; soru metnini, şıkları ve orijinal şekli bozma veya silme.
- Sorunun şekli ÜSTÜNE doğrudan çizerek adım adım görsel çözüm üret (her kritik hamle için ayrı bir adım görseli veya net numaralandırılmış temiz görsel serisi: **Adım 1 → Adım 2 → Sonuç**).
- Renk kodlamasını tutarlı ve yüksek kontrastlı tut:
  - **Mavi / Yeşil:** Soruda verilen açılar, kenar uzunlukları, eşitlik/diklik/paralellik işaretleri.
  - **Kesikli Kırmızı / Turuncu:** Çözüm için yaptığın ek çizimler (dikme, paralel, yardımcı doğru, yarıçap, kenarortay vb.).
  - **Mor / Koyu Lacivert vurgulu etiketler:** Her adımda yeni bulduğun ara açılar, kenar uzunlukları ve son hedef değer (`x = ...`).
- Çizimler birbirine karışmasın, yazılar orijinal şeklin üstünü kapatıp okunmaz hale getirmesin; her ek çizim temiz, düz ve öğrenci defterinde hoca çizmiş gibi okunaklı olsun.
''';
      case QuestionDomain.physics:
        return '''

### Görsel Çözüm Kuralları (ŞEKLİN ÜSTÜNE ADIM ADIM ÇİZ)
- Orijinal soru fotoğrafını koruyarak doğrudan şeklin/devrenin/optik düzeneğin ÜSTÜNE adım adım yüksek kontrastlı çizimler oluştur.
- Kuvvet vektörlerini (serbest cisim diyagramı), bileşen ayrımını, akım yönlerini, düğüm harflendirmelerini veya ışın yollarını renk kodlu oklar ve net etiketlerle her adımda temizce göster.
- Yazılar orijinal soru metnini kapatmasın; her görsel adım, aşağıda anlattığın adım numarasıyla birebir eşleşsin.
''';
      case QuestionDomain.mathematics:
        return '''

### Görsel Çözüm Kuralları (SORU ÜSTÜNDE ADIM ADIM VURGULA VE ÇÖZ)
- Orijinal soru fotoğrafını temel alarak grafik, tablo veya kritik denklem bölgelerinin üstünde temiz renkli vurgular, kritik noktalar (eksen kesim, tepe noktası, sınır çizgileri) ve kısa adım etiketleriyle görsel çözüm oluştur.
- İşlem adımları temiz, ferah ve okunaklı olsun; orijinal metin görünür kalsın.
''';
      case QuestionDomain.verbal:
      case QuestionDomain.language:
      case QuestionDomain.social:
        return '''

### Görsel Çözüm Kuralları (METİN/ŞEKİL ÜSTÜNDE İŞARETLEME)
- Orijinal soru fotoğrafını bozmadan, cevaba götüren anahtar ifadeleri/bağlaçları/harita noktalarını temiz renkli alt çizgi veya kutularla işaretle; elenen şıkların yanına kısa gerekçe işareti koy ve doğru şıkkı net biçimde vurgula.
''';
      case QuestionDomain.chemistry:
      case QuestionDomain.biology:
      case QuestionDomain.general:
        return '''

### Görsel Çözüm Kuralları (SORU ÜSTÜNE ADIM ADIM İŞARETLE VE ÇÖZ)
- Orijinal soru fotoğrafını koruyarak şekil, şema, tablo veya kritik verilerin üstüne yüksek kontrastlı renklerle adım adım işaretleme ve okunaklı ara sonuç etiketleri ekle.
- Görsel adımlar düzenli, ferah ve aşağıdaki yazılı adımlarla birebir uyumlu olsun.
''';
    }
  }

  static String _explanationFormatFor(
    QuestionDomain domain, {
    required bool withVisualSteps,
  }) {
    final stepHint = withVisualSteps
        ? 'Her adımı yukarıda/arada ürettiğin görsellerle eşleştirerek (**Adım 1**, **Adım 2**, ...) numaralandır.'
        : 'Her adımı (**Adım 1**, **Adım 2**, ...) şeklinde mantıksal sırayla numaralandır.';

    final domainExtra = switch (domain) {
      QuestionDomain.geometry =>
        'Kullandığın her geometri kuralını/teoremini açık adıyla yaz (ör. Pisagor, Öklid, Açıortay, Muhteşem Üçlü, Benzerlik, Çevre Açı) ve o ek çizimi *neden* yaptığımızı sezgisel olarak açıkla.',
      QuestionDomain.mathematics =>
        'Her cebirsel geçişi atlamadan göster, tanım kümesi/kök kontrolü gerekiyorsa belirt ve varsa daha hızlı bir **Sınav Pratik Yolu** ekle.',
      QuestionDomain.physics =>
        'Kullanılan fizik yasasını, formülünü, vektör yönlerini ve SI birimlerini açıkça belirt.',
      QuestionDomain.verbal || QuestionDomain.language || QuestionDomain.social =>
        'Doğru şıkkı kanıtladıktan sonra diğer çeldirici şıkların neden elendiğini birer kısa cümleyle açıkla.',
      _ => 'Kullandığın temel kuralı veya formülü açık adıyla belirt.',
    };

    return '''

### Türkçe Anlatım Formatı
1. **Soruda Verilenler ve İstenen:** Fotoğraftaki tüm verileri ve bizden tam olarak ne istendiğini kısa maddelerle listele.
2. **Çözüm Stratejisi (Nereden Başlıyoruz?):** Bu soru tipini görünce ilk bakacağımız ipucunu ve çözüm fikrini 1-2 cümlede sezgisel olarak anlat.
3. **Adım Adım Çözüm:** $stepHint $domainExtra
4. **Sonuç ve Doğru Şık:** Nihai sonucu ve (fotoğrafta şıklar varsa) doğru seçeneği kalın harfle netçe belirt.
5. **Sınav İpucu & Dikkat Edilecek Tuzak:** Öğrencilerin bu soruda en sık düştüğü hatayı ve benzer soruda hız kazandıracak 1-2 cümlelik altın kuralı ekle.
''';
  }

  static String _buildContextBlock({
    required String subject,
    required String topic,
    required String bookName,
    required String note,
    required String customInstruction,
  }) {
    final lines = <String>[];
    if (subject.trim().isNotEmpty) lines.add('- Ders: ${subject.trim()}');
    if (topic.trim().isNotEmpty) lines.add('- Konu: ${topic.trim()}');
    if (bookName.trim().isNotEmpty) lines.add('- Kaynak: ${bookName.trim()}');
    if (note.trim().isNotEmpty) lines.add('- Öğrencinin Notu: ${note.trim()}');
    if (customInstruction.trim().isNotEmpty) {
      lines.add('- Ek İstek: ${customInstruction.trim()}');
    }
    if (lines.isEmpty) return '';
    return '\n\n### Soru Bağlamı\n${lines.join('\n')}';
  }
}
