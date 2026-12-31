import 'package:flutter/material.dart';
import '../providers/app_state.dart';

class RevisionEntry {
  final String version;
  final String summary;

  const RevisionEntry({
    required this.version,
    required this.summary,
  });
}

const List<RevisionEntry> appRevisionHistory = [
  RevisionEntry(
    version: 'v3.51',
    summary:
        'Sol üstteki revizyon numarasına tıklanınca açılan Sürüm Geçmişi (rev. listesi ve özet değişiklikler) pop-up penceresi eklendi.',
  ),
  RevisionEntry(
    version: 'v3.50',
    summary: 'Projeler (Zaman Takibi) sayfasının üst çubuğuna "+ Proje Ekle" butonu eklendi.',
  ),
  RevisionEntry(
    version: 'v3.49',
    summary:
        'Notlar sayfasının en üstüne yan yana etiket filtre satırı ve 6 etiketten sonrası için "Tüm Etiketler" pop-up penceresi eklendi.',
  ),
  RevisionEntry(
    version: 'v3.48',
    summary:
        'Notlara çok seviyeli madde başlığı özelliği eklendi (Tab / Shift+Tab ile girinti ve farklı seviye sembolleri: • ◦ ▪ ▫).',
  ),
  RevisionEntry(
    version: 'v3.47',
    summary:
        'Görevler ekranının en başına tarihli ve tarihsiz tüm görevleri eklenme sırasına göre listeleyen "Tümü" sekmesi eklendi.',
  ),
  RevisionEntry(
    version: 'v3.46',
    summary:
        'Notlar editöründe metin seçildiğinde Kes / Kopyala / Yapıştır / Tümünü Seç araç çubuğunun görünmesi sağlandı.',
  ),
  RevisionEntry(
    version: 'v3.45',
    summary:
        'Süresiz noktasal Hatırlatma özelliği eklendi (sol kenara dayalı nokta, hover baloncuk başlığı, bildirim varsayılan kapalı).',
  ),
  RevisionEntry(
    version: 'v3.44',
    summary:
        'Akıllı kelimelerde alt-metin yanlış eşleşmesi düzeltildi (örn. "Al:" artık "Sosyal" ile eşleşmez, tam kelime eşleşmesi kullanılır).',
  ),
  RevisionEntry(
    version: 'v3.43',
    summary:
        'Yan yana çakışan takvim kartlarının genişliği eşit bölünerek kısa kartın arkada kalması düzeltildi.',
  ),
  RevisionEntry(
    version: 'v3.42',
    summary:
        'Aynı saatte başlayan çakışan etkinliklerde uzun etkinliğin solda yer alması (Google Calendar düzeni) sağlandı.',
  ),
  RevisionEntry(
    version: 'v3.41',
    summary:
        'Notlar için son değişikliğe göre (varsayılan) ve manuel sıra seçenekli genişletilebilir sıralama menüsü eklendi.',
  ),
  RevisionEntry(
    version: 'v3.40',
    summary:
        'Yüzdesel projelere varsayılan %50 başarı limiti eklendi, sayısal değerin yüzdeye taşması (%800) düzeltildi ve Pas sayısı gösterimi eklendi.',
  ),
  RevisionEntry(
    version: 'v3.39',
    summary:
        'Aylık görünümde ayın 1. günü rozeti tek satıra alındı, hücre kaydırma çubukları kaldırıldı, 0 değeri geçerli kayıt sayıldı.',
  ),
  RevisionEntry(
    version: 'v3.38',
    summary:
        'Akıllı kelimelerde ":" öneki eşleştirmesi, özel bildirim süresi, aylık ay geçiş tonu ve 3 renkli proje limit durumu eklendi.',
  ),
  RevisionEntry(
    version: 'v3.37',
    summary:
        'Akıllı kelime ile mevcut etkinliğin üzerine oluşturulan yeni kayıtların yinelenen temizlik tarafından silinmesi düzeltildi.',
  ),
  RevisionEntry(
    version: 'v3.36',
    summary: 'Takvim ve yardımcı dosyalardaki Türkçe karakter (UTF-8) kodlama hataları düzeltildi.',
  ),
  RevisionEntry(
    version: 'v3.35',
    summary: 'Takvim yardımcı sınıfları ayrı dosyaya taşındı ve kod derleme hataları temizlendi.',
  ),
  RevisionEntry(
    version: 'v3.34',
    summary:
        'Günlük altındaki süre bazlı proje kayıtlarında yüzdesellik seçilmemişse sağ üst rozet boş bırakıldı.',
  ),
  RevisionEntry(
    version: 'v3.33',
    summary:
        'Haftalık/Günlük üst başlık satırının kaybolma hatası düzeltildi ve tüm gün paneline ince kılavuz çizgileri eklendi.',
  ),
  RevisionEntry(
    version: 'v3.30',
    summary: 'Seçili takvim etkinlik ve görevleri için Ctrl/Cmd + C, X, V klavye kısayolları eklendi.',
  ),
  RevisionEntry(
    version: 'v3.29',
    summary:
        'Projelere başarı limiti, "Tersine Çalış" modu ve limit altı kayıtların Pas serisine eklenmesi özelliği eklendi.',
  ),
  RevisionEntry(
    version: 'v3.28',
    summary: 'Hızlı ekleme paneline 30 dk, 40 dk, 1 sa, 1.5 sa, 2 sa, 3 sa hazır süre seçenekleri eklendi.',
  ),
  RevisionEntry(
    version: 'v3.27',
    summary: 'Hızlı ekle (+) ile mevcut etkinlik veya boş saate kayıt ekleme hatası giderildi.',
  ),
  RevisionEntry(
    version: 'v3.26',
    summary: 'Analiz ekranına haftalık toplam boş vakit ve bu haftadan kalan saat kartları eklendi.',
  ),
  RevisionEntry(
    version: 'v3.25',
    summary: 'Günün Projeleri bölümüne Kompakt / Detaylı görünüm ve yan yana 0-25-50-75-100 puan seçimi eklendi.',
  ),
  RevisionEntry(
    version: 'v3.24',
    summary: 'Haftalık saat limitleri (ödev takibi) ve takvim haftası bazlı analiz görünümü eklendi.',
  ),
];

void showRevisionHistoryDialog(BuildContext context) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  showDialog(
    context: context,
    builder: (ctx) {
      return AlertDialog(
        titlePadding: const EdgeInsets.fromLTRB(20, 18, 16, 10),
        contentPadding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        title: Row(
          children: [
            Icon(Icons.history, color: Colors.blue.shade600, size: 22),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'Sürüm Geçmişi',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.blue.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: Colors.blue.withValues(alpha: 0.45),
                ),
              ),
              child: Text(
                'v${AppState.appVersion}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: Colors.blue.shade700,
                ),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 460,
          height: MediaQuery.of(ctx).size.height * 0.58,
          child: ListView.separated(
            itemCount: appRevisionHistory.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final entry = appRevisionHistory[index];
              final isLatest = index == 0;
              return Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: isLatest
                      ? Colors.blue.withValues(alpha: isDark ? 0.16 : 0.08)
                      : (isDark
                          ? Colors.white.withValues(alpha: 0.04)
                          : Colors.grey.shade50),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: isLatest
                        ? Colors.blue.withValues(alpha: 0.5)
                        : (isDark
                            ? Colors.white12
                            : Colors.grey.shade200),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: isLatest
                            ? Colors.blue.shade600
                            : (isDark
                                ? Colors.grey.shade800
                                : Colors.grey.shade200),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        entry.version,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                          color: isLatest
                              ? Colors.white
                              : (isDark ? Colors.white70 : Colors.black87),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (isLatest)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 3),
                              child: Text(
                                'SON SÜRÜM',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 0.5,
                                  color: Colors.blue.shade700,
                                ),
                              ),
                            ),
                          Text(
                            entry.summary,
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.35,
                              color: isDark ? Colors.white70 : Colors.black87,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Kapat'),
          ),
        ],
      );
    },
  );
}
