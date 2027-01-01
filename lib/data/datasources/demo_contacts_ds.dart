import '../../domain/models/contact_model.dart';

/// Built-in sample contacts so users can immediately test one-click Google Workspace
/// and Microsoft 365 sign-in before configuring production OAuth Client IDs.
class DemoContactsDataSource {
  static List<AppContact> googleWorkspaceDemo() {
    final now = DateTime.now();
    return [
      AppContact(
        id: 'demo_gw_1',
        displayName: 'Nguyễn Minh Quân',
        phoneNumber: '+84 912 345 678',
        email: 'quan.nm@coquan.gov.vn',
        department: 'Ban Giám đốc',
        jobTitle: 'Phó Giám đốc',
        officeLocation: 'Tầng 5 — Trụ sở chính',
        sources: const [ContactSource.googleWorkspace],
        notes: 'Danh bạ nội bộ Google Workspace (Chế độ Demo).',
        updatedAt: now,
      ),
      AppContact(
        id: 'demo_gw_2',
        displayName: 'Hoàng Gia Huy',
        phoneNumber: '+84 945 119 882',
        email: 'huy.hg@coquan.gov.vn',
        department: 'Ban Giám đốc',
        jobTitle: 'Giám đốc',
        officeLocation: 'Tầng 5 — Phòng 501',
        sources: const [ContactSource.googleWorkspace],
        notes: 'Danh bạ nội bộ Google Workspace (Chế độ Demo).',
        updatedAt: now,
      ),
      AppContact(
        id: 'demo_gw_3',
        displayName: 'Lê Hoàng Nam',
        phoneNumber: '+84 904 887 123',
        email: 'nam.lh@coquan.gov.vn',
        department: 'Công nghệ thông tin',
        jobTitle: 'Kỹ sư Phần mềm',
        officeLocation: 'Tầng 3 — Phòng 304',
        sources: const [ContactSource.googleWorkspace],
        notes: 'Phụ trách tích hợp hệ thống và ứng dụng nội bộ.',
        updatedAt: now,
      ),
      AppContact(
        id: 'demo_gw_4',
        displayName: 'Đỗ Quốc Bảo',
        phoneNumber: '+84 936 701 554',
        email: 'bao.dq@coquan.gov.vn',
        department: 'Hành chính - Nhân sự',
        jobTitle: 'Chuyên viên Nhân sự',
        officeLocation: 'Tầng 1 — Phòng 105',
        sources: const [ContactSource.googleWorkspace],
        notes: 'Quản lý hồ sơ cán bộ và cấp tài khoản domain.',
        updatedAt: now,
      ),
      AppContact(
        id: 'demo_gw_5',
        displayName: 'Ngô Đức Anh',
        phoneNumber: '+84 913 778 900',
        email: 'anh.nd@coquan.gov.vn',
        department: 'Tài chính - Kế toán',
        jobTitle: 'Chuyên viên Tài chính',
        officeLocation: 'Tầng 2 — Phòng 203',
        sources: const [ContactSource.googleWorkspace],
        notes: 'Phụ trách dự toán và thiết bị CNTT.',
        updatedAt: now,
      ),
    ];
  }

  static List<AppContact> microsoft365Demo() {
    final now = DateTime.now();
    return [
      AppContact(
        id: 'demo_ms_1',
        displayName: 'Trần Thu Hà',
        phoneNumber: '+84 983 221 409',
        email: 'ha.tt@coquan.onmicrosoft.com',
        department: 'Công nghệ thông tin',
        jobTitle: 'Trưởng phòng Hạ tầng số',
        officeLocation: 'Tầng 3 — Phòng 302',
        sources: const [ContactSource.microsoft365],
        notes: 'Danh bạ nội bộ Microsoft 365 / Entra ID (Chế độ Demo).',
        updatedAt: now,
      ),
      AppContact(
        id: 'demo_ms_2',
        displayName: 'Phạm Thị Lan Anh',
        phoneNumber: '+84 977 512 908',
        email: 'lananh.pt@coquan.onmicrosoft.com',
        department: 'Tài chính - Kế toán',
        jobTitle: 'Kế toán trưởng',
        officeLocation: 'Tầng 2 — Phòng 201',
        sources: const [ContactSource.microsoft365],
        notes: 'Liên hệ duyệt chứng từ và thanh toán dự án.',
        updatedAt: now,
      ),
      AppContact(
        id: 'demo_ms_3',
        displayName: 'Vũ Ngọc Mai',
        phoneNumber: '+84 918 443 210',
        email: 'mai.vn@coquan.onmicrosoft.com',
        department: 'Hành chính - Nhân sự',
        jobTitle: 'Trưởng phòng Hành chính',
        officeLocation: 'Tầng 1 — Phòng 101',
        sources: const [ContactSource.microsoft365],
        notes: 'Phụ trách văn thư và lịch họp cơ quan.',
        updatedAt: now,
      ),
    ];
  }
}
