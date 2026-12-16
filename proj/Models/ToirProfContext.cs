using System;
using System.Collections.Generic;
using Microsoft.EntityFrameworkCore;

namespace proj.Models;

public partial class ToirProfContext : DbContext
{
    public ToirProfContext()
    {
    }

    public ToirProfContext(DbContextOptions<ToirProfContext> options)
        : base(options)
    {
    }

    public virtual DbSet<AuditLog> AuditLogs { get; set; }

    public virtual DbSet<Brigade> Brigades { get; set; }

    public virtual DbSet<BrigadeMember> BrigadeMembers { get; set; }

    public virtual DbSet<Equipment> Equipment { get; set; }

    public virtual DbSet<EquipmentStatusHistory> EquipmentStatusHistories { get; set; }

    public virtual DbSet<MaintenanceSchedule> MaintenanceSchedules { get; set; }

    public virtual DbSet<MaintenanceType> MaintenanceTypes { get; set; }

    public virtual DbSet<Material> Materials { get; set; }

    public virtual DbSet<RefreshToken> RefreshTokens { get; set; }

    public virtual DbSet<ReportLink> ReportLinks { get; set; }

    public virtual DbSet<User> Users { get; set; }

    public virtual DbSet<WorkOrder> WorkOrders { get; set; }

    public virtual DbSet<WorkOrderMaterial> WorkOrderMaterials { get; set; }

    public virtual DbSet<WorkOrderStatusHistory> WorkOrderStatusHistories { get; set; }

    public virtual DbSet<Workshop> Workshops { get; set; }

    protected override void OnConfiguring(DbContextOptionsBuilder optionsBuilder)
#warning To protect potentially sensitive information in your connection string, you should move it out of source code. You can avoid scaffolding the connection string by using the Name= syntax to read it from configuration - see https://go.microsoft.com/fwlink/?linkid=2131148. For more guidance on storing connection strings, see https://go.microsoft.com/fwlink/?LinkId=723263.
        => optionsBuilder.UseNpgsql("Host=localhost;Port=5432;Database=toir_prof;Username=postgres;Password=postgres");

    protected override void OnModelCreating(ModelBuilder modelBuilder)
    {
        modelBuilder.Entity<AuditLog>(entity =>
        {
            entity.HasKey(e => e.Id).HasName("audit_log_pkey");

            entity.ToTable("audit_log", tb => tb.HasComment("Журнал аудита изменений; заполняется триггерами trg_audit_*; пользователь — из GUC app.current_user_id"));

            entity.HasIndex(e => e.Action, "idx_audit_action");

            entity.HasIndex(e => new { e.EntityType, e.EntityId }, "idx_audit_entity");

            entity.HasIndex(e => e.OccurredAt, "idx_audit_occurred_at").IsDescending();

            entity.HasIndex(e => e.UserId, "idx_audit_user");

            entity.Property(e => e.Id).HasColumnName("id");
            entity.Property(e => e.Action).HasColumnName("action");
            entity.Property(e => e.EntityId)
                .HasComment("Идентификатор сущности (uuid в текстовом виде)")
                .HasColumnName("entity_id");
            entity.Property(e => e.EntityType)
                .HasComment("equipment | work_order | work_order_material | maintenance_schedule | maintenance_type | material | user | brigade")
                .HasColumnName("entity_type");
            entity.Property(e => e.IpAddress).HasColumnName("ip_address");
            entity.Property(e => e.NewValue)
                .HasColumnType("jsonb")
                .HasColumnName("new_value");
            entity.Property(e => e.OccurredAt)
                .HasDefaultValueSql("now()")
                .HasColumnName("occurred_at");
            entity.Property(e => e.OldValue)
                .HasColumnType("jsonb")
                .HasColumnName("old_value");
            entity.Property(e => e.UserId).HasColumnName("user_id");

            entity.HasOne(d => d.User).WithMany(p => p.AuditLogs)
                .HasForeignKey(d => d.UserId)
                .OnDelete(DeleteBehavior.SetNull)
                .HasConstraintName("fk_audit_user");
        });

        modelBuilder.Entity<Brigade>(entity =>
        {
            entity.HasKey(e => e.Id).HasName("brigades_pkey");

            entity.ToTable("brigades", tb => tb.HasComment("Ремонтные бригады; workshop_id IS NULL — мобильная бригада"));

            entity.HasIndex(e => e.WorkshopId, "idx_brigades_workshop");

            entity.HasIndex(e => e.Code, "uq_brigades_code").IsUnique();

            entity.HasIndex(e => e.Name, "uq_brigades_name").IsUnique();

            entity.Property(e => e.Id)
                .HasDefaultValueSql("gen_random_uuid()")
                .HasColumnName("id");
            entity.Property(e => e.Code)
                .HasMaxLength(20)
                .HasColumnName("code");
            entity.Property(e => e.CreatedAt)
                .HasDefaultValueSql("now()")
                .HasColumnName("created_at");
            entity.Property(e => e.IsActive)
                .HasDefaultValue(true)
                .HasColumnName("is_active");
            entity.Property(e => e.Name).HasColumnName("name");
            entity.Property(e => e.Specialization).HasColumnName("specialization");
            entity.Property(e => e.UpdatedAt)
                .HasDefaultValueSql("now()")
                .HasColumnName("updated_at");
            entity.Property(e => e.WorkshopId).HasColumnName("workshop_id");

            entity.HasOne(d => d.Workshop).WithMany(p => p.Brigades)
                .HasForeignKey(d => d.WorkshopId)
                .OnDelete(DeleteBehavior.Restrict)
                .HasConstraintName("fk_brigades_workshop");
        });

        modelBuilder.Entity<BrigadeMember>(entity =>
        {
            entity.HasKey(e => new { e.BrigadeId, e.UserId }).HasName("pk_brigade_members");

            entity.ToTable("brigade_members", tb => tb.HasComment("Состав бригад; пользователь может состоять только в одной бригаде"));

            entity.HasIndex(e => e.UserId, "idx_brigade_members_user");

            entity.HasIndex(e => e.UserId, "uq_brigade_members_user").IsUnique();

            entity.Property(e => e.BrigadeId).HasColumnName("brigade_id");
            entity.Property(e => e.UserId).HasColumnName("user_id");
            entity.Property(e => e.IsForeman)
                .HasComment("Признак бригадира (по контракту — один бригадир на бригаду, контролируется API)")
                .HasColumnName("is_foreman");
            entity.Property(e => e.JoinedAt)
                .HasDefaultValueSql("now()")
                .HasColumnName("joined_at");

            entity.HasOne(d => d.Brigade).WithMany(p => p.BrigadeMembers)
                .HasForeignKey(d => d.BrigadeId)
                .HasConstraintName("fk_brigade_members_brigade");

            entity.HasOne(d => d.User).WithOne(p => p.BrigadeMember)
                .HasForeignKey<BrigadeMember>(d => d.UserId)
                .OnDelete(DeleteBehavior.Restrict)
                .HasConstraintName("fk_brigade_members_user");
        });

        modelBuilder.Entity<Equipment>(entity =>
        {
            entity.HasKey(e => e.Id).HasName("equipment_pkey");

            entity.ToTable("equipment", tb => tb.HasComment("Единицы оборудования; удаление запрещено при наличии заявок/графика (RESTRICT)"));

            entity.HasIndex(e => e.Name, "idx_equipment_name");

            entity.HasIndex(e => e.Status, "idx_equipment_status");

            entity.HasIndex(e => e.WorkshopId, "idx_equipment_workshop");

            entity.HasIndex(e => e.InventoryNumber, "uq_equipment_inventory_number").IsUnique();

            entity.Property(e => e.Id)
                .HasDefaultValueSql("gen_random_uuid()")
                .HasColumnName("id");
            entity.Property(e => e.CommissionedAt)
                .HasComment("Дата ввода в эксплуатацию (commissioned)")
                .HasColumnName("commissioned_at");
            entity.Property(e => e.CreatedAt)
                .HasDefaultValueSql("now()")
                .HasColumnName("created_at");
            entity.Property(e => e.CreatedBy).HasColumnName("created_by");
            entity.Property(e => e.DecommissionedAt).HasColumnName("decommissioned_at");
            entity.Property(e => e.InventoryNumber)
                .HasMaxLength(50)
                .HasColumnName("inventory_number");
            entity.Property(e => e.Manufacturer).HasColumnName("manufacturer");
            entity.Property(e => e.Model).HasColumnName("model");
            entity.Property(e => e.Name).HasColumnName("name");
            entity.Property(e => e.PassportUrl).HasColumnName("passport_url");
            entity.Property(e => e.PutIntoOperationAt)
                .HasComment("Дата начала эксплуатации; не позже CURRENT_DATE")
                .HasColumnName("put_into_operation_at");
            entity.Property(e => e.SerialNumber).HasColumnName("serial_number");
            entity.Property(e => e.Status)
                .HasDefaultValueSql("'в работе'::text")
                .HasComment("в работе | в ремонте | в простое | выведено из эксплуатации")
                .HasColumnName("status");
            entity.Property(e => e.UpdatedAt)
                .HasDefaultValueSql("now()")
                .HasColumnName("updated_at");
            entity.Property(e => e.UpdatedBy).HasColumnName("updated_by");
            entity.Property(e => e.WarrantyUntil).HasColumnName("warranty_until");
            entity.Property(e => e.WorkshopId).HasColumnName("workshop_id");

            entity.HasOne(d => d.CreatedByNavigation).WithMany(p => p.EquipmentCreatedByNavigations)
                .HasForeignKey(d => d.CreatedBy)
                .OnDelete(DeleteBehavior.SetNull)
                .HasConstraintName("fk_equipment_created_by");

            entity.HasOne(d => d.UpdatedByNavigation).WithMany(p => p.EquipmentUpdatedByNavigations)
                .HasForeignKey(d => d.UpdatedBy)
                .OnDelete(DeleteBehavior.SetNull)
                .HasConstraintName("fk_equipment_updated_by");

            entity.HasOne(d => d.Workshop).WithMany(p => p.Equipment)
                .HasForeignKey(d => d.WorkshopId)
                .OnDelete(DeleteBehavior.Restrict)
                .HasConstraintName("fk_equipment_workshop");
        });

        modelBuilder.Entity<EquipmentStatusHistory>(entity =>
        {
            entity.HasKey(e => e.Id).HasName("equipment_status_history_pkey");

            entity.ToTable("equipment_status_history", tb => tb.HasComment("История изменения статусов оборудования; заполняется триггером trg_equipment_status_history"));

            entity.HasIndex(e => e.ChangedBy, "idx_equipment_history_changed_by");

            entity.HasIndex(e => new { e.EquipmentId, e.ChangedAt }, "idx_equipment_history_equipment").IsDescending(false, true);

            entity.HasIndex(e => e.WorkOrderId, "idx_equipment_history_work_order");

            entity.Property(e => e.Id).HasColumnName("id");
            entity.Property(e => e.ChangedAt)
                .HasDefaultValueSql("now()")
                .HasColumnName("changed_at");
            entity.Property(e => e.ChangedBy).HasColumnName("changed_by");
            entity.Property(e => e.EquipmentId).HasColumnName("equipment_id");
            entity.Property(e => e.NewStatus).HasColumnName("new_status");
            entity.Property(e => e.OldStatus).HasColumnName("old_status");
            entity.Property(e => e.Reason).HasColumnName("reason");
            entity.Property(e => e.WorkOrderId).HasColumnName("work_order_id");

            entity.HasOne(d => d.ChangedByNavigation).WithMany(p => p.EquipmentStatusHistories)
                .HasForeignKey(d => d.ChangedBy)
                .OnDelete(DeleteBehavior.SetNull)
                .HasConstraintName("fk_equipment_history_changed_by");

            entity.HasOne(d => d.Equipment).WithMany(p => p.EquipmentStatusHistories)
                .HasForeignKey(d => d.EquipmentId)
                .HasConstraintName("fk_equipment_history_equipment");

            entity.HasOne(d => d.WorkOrder).WithMany(p => p.EquipmentStatusHistories)
                .HasForeignKey(d => d.WorkOrderId)
                .OnDelete(DeleteBehavior.SetNull)
                .HasConstraintName("fk_equipment_history_work_order");
        });

        modelBuilder.Entity<MaintenanceSchedule>(entity =>
        {
            entity.HasKey(e => e.Id).HasName("maintenance_schedule_pkey");

            entity.ToTable("maintenance_schedule", tb => tb.HasComment("График плановых ТО; запись графика связана с заявкой отношением 0..1—0..1 (work_orders.schedule_id UNIQUE)"));

            entity.HasIndex(e => e.BrigadeId, "idx_schedule_brigade");

            entity.HasIndex(e => e.EquipmentId, "idx_schedule_equipment");

            entity.HasIndex(e => e.PlannedDate, "idx_schedule_planned_date");

            entity.HasIndex(e => e.Status, "idx_schedule_status");

            entity.HasIndex(e => new { e.Status, e.PlannedDate }, "idx_schedule_status_date");

            entity.HasIndex(e => e.MaintenanceTypeId, "idx_schedule_type");

            entity.HasIndex(e => new { e.EquipmentId, e.MaintenanceTypeId, e.PlannedDate }, "uq_schedule_equipment_type_date").IsUnique();

            entity.Property(e => e.Id)
                .HasDefaultValueSql("gen_random_uuid()")
                .HasColumnName("id");
            entity.Property(e => e.BrigadeId).HasColumnName("brigade_id");
            entity.Property(e => e.CompletedAt).HasColumnName("completed_at");
            entity.Property(e => e.CreatedAt)
                .HasDefaultValueSql("now()")
                .HasColumnName("created_at");
            entity.Property(e => e.CreatedBy).HasColumnName("created_by");
            entity.Property(e => e.EquipmentId).HasColumnName("equipment_id");
            entity.Property(e => e.MaintenanceTypeId).HasColumnName("maintenance_type_id");
            entity.Property(e => e.Notes).HasColumnName("notes");
            entity.Property(e => e.PlannedDate).HasColumnName("planned_date");
            entity.Property(e => e.Status)
                .HasDefaultValueSql("'запланировано'::text")
                .HasComment("запланировано | назначено | выполняется | выполнено | отменено | просрочено")
                .HasColumnName("status");
            entity.Property(e => e.UpdatedAt)
                .HasDefaultValueSql("now()")
                .HasColumnName("updated_at");

            entity.HasOne(d => d.Brigade).WithMany(p => p.MaintenanceSchedules)
                .HasForeignKey(d => d.BrigadeId)
                .OnDelete(DeleteBehavior.SetNull)
                .HasConstraintName("fk_schedule_brigade");

            entity.HasOne(d => d.CreatedByNavigation).WithMany(p => p.MaintenanceSchedules)
                .HasForeignKey(d => d.CreatedBy)
                .OnDelete(DeleteBehavior.SetNull)
                .HasConstraintName("fk_schedule_created_by");

            entity.HasOne(d => d.Equipment).WithMany(p => p.MaintenanceSchedules)
                .HasForeignKey(d => d.EquipmentId)
                .OnDelete(DeleteBehavior.Restrict)
                .HasConstraintName("fk_schedule_equipment");

            entity.HasOne(d => d.MaintenanceType).WithMany(p => p.MaintenanceSchedules)
                .HasForeignKey(d => d.MaintenanceTypeId)
                .OnDelete(DeleteBehavior.Restrict)
                .HasConstraintName("fk_schedule_maintenance_type");
        });

        modelBuilder.Entity<MaintenanceType>(entity =>
        {
            entity.HasKey(e => e.Id).HasName("maintenance_types_pkey");

            entity.ToTable("maintenance_types", tb => tb.HasComment("Справочник видов ТОиР (TO-1..TO-4 — периодические, TP/KR — по факту)"));

            entity.HasIndex(e => e.Code, "uq_maintenance_types_code").IsUnique();

            entity.Property(e => e.Id)
                .HasDefaultValueSql("gen_random_uuid()")
                .HasColumnName("id");
            entity.Property(e => e.Code)
                .HasMaxLength(20)
                .HasColumnName("code");
            entity.Property(e => e.CreatedAt)
                .HasDefaultValueSql("now()")
                .HasColumnName("created_at");
            entity.Property(e => e.Description).HasColumnName("description");
            entity.Property(e => e.IsActive)
                .HasDefaultValue(true)
                .HasColumnName("is_active");
            entity.Property(e => e.Name).HasColumnName("name");
            entity.Property(e => e.PeriodicityUnit)
                .HasComment("дни | моточасы; моточасы в расчёте дат не используются (см. DATABASE.md)")
                .HasColumnName("periodicity_unit");
            entity.Property(e => e.PeriodicityValue)
                .HasComment("Периодичность (число); NULL вместе с periodicity_unit — непериодический вид (TP/KR)")
                .HasColumnName("periodicity_value");
            entity.Property(e => e.PlannedDurationHours)
                .HasPrecision(6, 2)
                .HasColumnName("planned_duration_hours");
            entity.Property(e => e.RequiresShutdown).HasColumnName("requires_shutdown");
            entity.Property(e => e.UpdatedAt)
                .HasDefaultValueSql("now()")
                .HasColumnName("updated_at");
        });

        modelBuilder.Entity<Material>(entity =>
        {
            entity.HasKey(e => e.Id).HasName("materials_pkey");

            entity.ToTable("materials", tb => tb.HasComment("Складской справочник материалов и запчастей; остаток уменьшается триггером списания по заявке"));

            entity.HasIndex(e => e.IsActive, "idx_materials_active");

            entity.HasIndex(e => e.Name, "idx_materials_name");

            entity.HasIndex(e => e.Code, "uq_materials_code").IsUnique();

            entity.Property(e => e.Id)
                .HasDefaultValueSql("gen_random_uuid()")
                .HasColumnName("id");
            entity.Property(e => e.Code)
                .HasMaxLength(20)
                .HasComment("Код материала (например, М-001 — кириллическая «М»)")
                .HasColumnName("code");
            entity.Property(e => e.CreatedAt)
                .HasDefaultValueSql("now()")
                .HasColumnName("created_at");
            entity.Property(e => e.IsActive)
                .HasDefaultValue(true)
                .HasColumnName("is_active");
            entity.Property(e => e.MinStock)
                .HasPrecision(12, 3)
                .HasColumnName("min_stock");
            entity.Property(e => e.Name).HasColumnName("name");
            entity.Property(e => e.Price)
                .HasPrecision(12, 2)
                .HasColumnName("price");
            entity.Property(e => e.StockQuantity)
                .HasPrecision(12, 3)
                .HasColumnName("stock_quantity");
            entity.Property(e => e.StorageLocation).HasColumnName("storage_location");
            entity.Property(e => e.Supplier).HasColumnName("supplier");
            entity.Property(e => e.Unit).HasColumnName("unit");
            entity.Property(e => e.UpdatedAt)
                .HasDefaultValueSql("now()")
                .HasColumnName("updated_at");
        });

        modelBuilder.Entity<RefreshToken>(entity =>
        {
            entity.HasKey(e => e.Id).HasName("refresh_tokens_pkey");

            entity.ToTable("refresh_tokens", tb => tb.HasComment("Refresh-токены (хранится SHA-256 хеш); ротация и отзыв — API"));

            entity.HasIndex(e => e.ExpiresAt, "idx_refresh_tokens_expires_at");

            entity.HasIndex(e => e.UserId, "idx_refresh_tokens_user");

            entity.HasIndex(e => e.TokenHash, "uq_refresh_tokens_hash").IsUnique();

            entity.Property(e => e.Id)
                .HasDefaultValueSql("gen_random_uuid()")
                .HasColumnName("id");
            entity.Property(e => e.CreatedAt)
                .HasDefaultValueSql("now()")
                .HasColumnName("created_at");
            entity.Property(e => e.ExpiresAt).HasColumnName("expires_at");
            entity.Property(e => e.RevokedAt).HasColumnName("revoked_at");
            entity.Property(e => e.TokenHash).HasColumnName("token_hash");
            entity.Property(e => e.UserId).HasColumnName("user_id");

            entity.HasOne(d => d.User).WithMany(p => p.RefreshTokens)
                .HasForeignKey(d => d.UserId)
                .HasConstraintName("fk_refresh_tokens_user");
        });

        modelBuilder.Entity<ReportLink>(entity =>
        {
            entity.HasKey(e => e.Id).HasName("report_links_pkey");

            entity.ToTable("report_links", tb => tb.HasComment("Временные ссылки на отчёты (TTL 15 секунд, контролируется API)"));

            entity.HasIndex(e => e.CreatedBy, "idx_report_links_created_by");

            entity.HasIndex(e => e.ExpiresAt, "idx_report_links_expires_at");

            entity.HasIndex(e => e.Token, "uq_report_links_token").IsUnique();

            entity.Property(e => e.Id)
                .HasDefaultValueSql("gen_random_uuid()")
                .HasColumnName("id");
            entity.Property(e => e.CreatedAt)
                .HasDefaultValueSql("now()")
                .HasColumnName("created_at");
            entity.Property(e => e.CreatedBy).HasColumnName("created_by");
            entity.Property(e => e.ExpiresAt).HasColumnName("expires_at");
            entity.Property(e => e.Params)
                .HasColumnType("jsonb")
                .HasColumnName("params");
            entity.Property(e => e.ReportType)
                .HasComment("equipment | work-order | workshop | materials | brigade")
                .HasColumnName("report_type");
            entity.Property(e => e.Token).HasColumnName("token");

            entity.HasOne(d => d.CreatedByNavigation).WithMany(p => p.ReportLinks)
                .HasForeignKey(d => d.CreatedBy)
                .OnDelete(DeleteBehavior.SetNull)
                .HasConstraintName("fk_report_links_created_by");
        });

        modelBuilder.Entity<User>(entity =>
        {
            entity.HasKey(e => e.Id).HasName("users_pkey");

            entity.ToTable("users", tb => tb.HasComment("Пользователи системы; физическое удаление запрещено (деактивация is_active=false)"));

            entity.HasIndex(e => e.IsActive, "idx_users_is_active");

            entity.HasIndex(e => e.Role, "idx_users_role");

            entity.HasIndex(e => e.WorkshopId, "idx_users_workshop");

            entity.HasIndex(e => e.Email, "uq_users_email").IsUnique();

            entity.HasIndex(e => e.Phone, "uq_users_phone").IsUnique();

            entity.Property(e => e.Id)
                .HasDefaultValueSql("gen_random_uuid()")
                .HasColumnName("id");
            entity.Property(e => e.Email)
                .HasComment("Уникальный email, только в нижнем регистре")
                .HasColumnName("email");
            entity.Property(e => e.FirstName).HasColumnName("first_name");
            entity.Property(e => e.IsActive)
                .HasDefaultValue(true)
                .HasColumnName("is_active");
            entity.Property(e => e.LastName).HasColumnName("last_name");
            entity.Property(e => e.MiddleName).HasColumnName("middle_name");
            entity.Property(e => e.PasswordHash)
                .HasComment("PBKDF2$<iterations>$<saltBase64>$<hashBase64> (PBKDF2-HMAC-SHA256)")
                .HasColumnName("password_hash");
            entity.Property(e => e.Phone).HasColumnName("phone");
            entity.Property(e => e.RegisteredAt)
                .HasDefaultValueSql("now()")
                .HasColumnName("registered_at");
            entity.Property(e => e.Role)
                .HasComment("admin | engineer | master | brigade_member | manager")
                .HasColumnName("role");
            entity.Property(e => e.UpdatedAt)
                .HasDefaultValueSql("now()")
                .HasColumnName("updated_at");
            entity.Property(e => e.WorkshopId)
                .HasComment("Цех (обязателен для master); для brigade_member привязка через brigade_members")
                .HasColumnName("workshop_id");

            entity.HasOne(d => d.Workshop).WithMany(p => p.Users)
                .HasForeignKey(d => d.WorkshopId)
                .OnDelete(DeleteBehavior.Restrict)
                .HasConstraintName("fk_users_workshop");
        });

        modelBuilder.Entity<WorkOrder>(entity =>
        {
            entity.HasKey(e => e.Id).HasName("work_orders_pkey");

            entity.ToTable("work_orders", tb => tb.HasComment("Заявки на ТО/ремонт; номер генерируется триггером, статусы — русские строки"));

            entity.HasIndex(e => e.ActualStartAt, "idx_work_orders_actual_start");

            entity.HasIndex(e => e.BrigadeId, "idx_work_orders_brigade");

            entity.HasIndex(e => e.CreatedAt, "idx_work_orders_created_at");

            entity.HasIndex(e => e.CreatedBy, "idx_work_orders_created_by");

            entity.HasIndex(e => e.EquipmentId, "idx_work_orders_equipment");

            entity.HasIndex(e => e.MasterId, "idx_work_orders_master");

            entity.HasIndex(e => e.PlannedEndAt, "idx_work_orders_planned_end");

            entity.HasIndex(e => e.Priority, "idx_work_orders_priority");

            entity.HasIndex(e => e.Status, "idx_work_orders_status");

            entity.HasIndex(e => e.OrderType, "idx_work_orders_type");

            entity.HasIndex(e => e.Number, "uq_work_orders_number").IsUnique();

            entity.HasIndex(e => e.ScheduleId, "uq_work_orders_schedule").IsUnique();

            entity.Property(e => e.Id)
                .HasDefaultValueSql("gen_random_uuid()")
                .HasColumnName("id");
            entity.Property(e => e.ActualEndAt).HasColumnName("actual_end_at");
            entity.Property(e => e.ActualStartAt).HasColumnName("actual_start_at");
            entity.Property(e => e.BrigadeId).HasColumnName("brigade_id");
            entity.Property(e => e.CancellationReason).HasColumnName("cancellation_reason");
            entity.Property(e => e.CreatedAt)
                .HasDefaultValueSql("now()")
                .HasColumnName("created_at");
            entity.Property(e => e.CreatedBy).HasColumnName("created_by");
            entity.Property(e => e.Description).HasColumnName("description");
            entity.Property(e => e.EquipmentId).HasColumnName("equipment_id");
            entity.Property(e => e.MaintenanceTypeId).HasColumnName("maintenance_type_id");
            entity.Property(e => e.MasterId).HasColumnName("master_id");
            entity.Property(e => e.Number)
                .HasMaxLength(32)
                .HasComment("Уникальный номер Z-<год>-<порядковый номер 4+ цифры>; генерируется trg_work_orders_number при NULL/пустом")
                .HasColumnName("number");
            entity.Property(e => e.OrderType).HasColumnName("order_type");
            entity.Property(e => e.PlannedEndAt).HasColumnName("planned_end_at");
            entity.Property(e => e.PlannedStartAt)
                .HasComment("Плановая дата начала; не раньше created_at (проверяется триггером trg_work_orders_dates)")
                .HasColumnName("planned_start_at");
            entity.Property(e => e.Priority)
                .HasDefaultValueSql("'средний'::text")
                .HasColumnName("priority");
            entity.Property(e => e.Reason).HasColumnName("reason");
            entity.Property(e => e.Report).HasColumnName("report");
            entity.Property(e => e.ScheduleId)
                .HasComment("Запись графика, из которой создана заявка (не более одной заявки на запись)")
                .HasColumnName("schedule_id");
            entity.Property(e => e.Status)
                .HasDefaultValueSql("'создана'::text")
                .HasComment("создана | назначена | в работе | ожидает материалов | выполнена | закрыта | отменена")
                .HasColumnName("status");
            entity.Property(e => e.UpdatedAt)
                .HasDefaultValueSql("now()")
                .HasColumnName("updated_at");

            entity.HasOne(d => d.Brigade).WithMany(p => p.WorkOrders)
                .HasForeignKey(d => d.BrigadeId)
                .OnDelete(DeleteBehavior.Restrict)
                .HasConstraintName("fk_work_orders_brigade");

            entity.HasOne(d => d.CreatedByNavigation).WithMany(p => p.WorkOrderCreatedByNavigations)
                .HasForeignKey(d => d.CreatedBy)
                .OnDelete(DeleteBehavior.Restrict)
                .HasConstraintName("fk_work_orders_created_by");

            entity.HasOne(d => d.Equipment).WithMany(p => p.WorkOrders)
                .HasForeignKey(d => d.EquipmentId)
                .OnDelete(DeleteBehavior.Restrict)
                .HasConstraintName("fk_work_orders_equipment");

            entity.HasOne(d => d.MaintenanceType).WithMany(p => p.WorkOrders)
                .HasForeignKey(d => d.MaintenanceTypeId)
                .OnDelete(DeleteBehavior.Restrict)
                .HasConstraintName("fk_work_orders_maintenance_type");

            entity.HasOne(d => d.Master).WithMany(p => p.WorkOrderMasters)
                .HasForeignKey(d => d.MasterId)
                .OnDelete(DeleteBehavior.Restrict)
                .HasConstraintName("fk_work_orders_master");

            entity.HasOne(d => d.Schedule).WithOne(p => p.WorkOrder)
                .HasForeignKey<WorkOrder>(d => d.ScheduleId)
                .OnDelete(DeleteBehavior.SetNull)
                .HasConstraintName("fk_work_orders_schedule");
        });

        modelBuilder.Entity<WorkOrderMaterial>(entity =>
        {
            entity.HasKey(e => e.Id).HasName("work_order_materials_pkey");

            entity.ToTable("work_order_materials", tb => tb.HasComment("Списанные по заявке материалы; INSERT уменьшает остаток, DELETE возвращает; UPDATE запрещён"));

            entity.HasIndex(e => e.MaterialId, "idx_wom_material");

            entity.HasIndex(e => e.WorkOrderId, "idx_wom_work_order");

            entity.HasIndex(e => e.WrittenOffAt, "idx_wom_written_off_at");

            entity.HasIndex(e => e.WrittenOffBy, "idx_wom_written_off_by");

            entity.Property(e => e.Id)
                .HasDefaultValueSql("gen_random_uuid()")
                .HasColumnName("id");
            entity.Property(e => e.MaterialId).HasColumnName("material_id");
            entity.Property(e => e.Quantity)
                .HasPrecision(12, 3)
                .HasColumnName("quantity");
            entity.Property(e => e.Total)
                .HasPrecision(14, 2)
                .HasComputedColumnSql("round((quantity * unit_price), 2)", true)
                .HasComment("Генерируемое поле: round(quantity * unit_price, 2)")
                .HasColumnName("total");
            entity.Property(e => e.UnitPrice)
                .HasPrecision(12, 2)
                .HasComment("Цена на момент списания (из materials.price, если не передана)")
                .HasColumnName("unit_price");
            entity.Property(e => e.WorkOrderId).HasColumnName("work_order_id");
            entity.Property(e => e.WrittenOffAt)
                .HasDefaultValueSql("now()")
                .HasColumnName("written_off_at");
            entity.Property(e => e.WrittenOffBy).HasColumnName("written_off_by");

            entity.HasOne(d => d.Material).WithMany(p => p.WorkOrderMaterials)
                .HasForeignKey(d => d.MaterialId)
                .OnDelete(DeleteBehavior.Restrict)
                .HasConstraintName("fk_wom_material");

            entity.HasOne(d => d.WorkOrder).WithMany(p => p.WorkOrderMaterials)
                .HasForeignKey(d => d.WorkOrderId)
                .HasConstraintName("fk_wom_work_order");

            entity.HasOne(d => d.WrittenOffByNavigation).WithMany(p => p.WorkOrderMaterials)
                .HasForeignKey(d => d.WrittenOffBy)
                .OnDelete(DeleteBehavior.SetNull)
                .HasConstraintName("fk_wom_written_off_by");
        });

        modelBuilder.Entity<WorkOrderStatusHistory>(entity =>
        {
            entity.HasKey(e => e.Id).HasName("work_order_status_history_pkey");

            entity.ToTable("work_order_status_history", tb => tb.HasComment("История статусов заявок; заполняется триггером trg_work_orders_status_history, comment — из GUC app.last_status_comment"));

            entity.HasIndex(e => e.ChangedBy, "idx_wo_history_changed_by");

            entity.HasIndex(e => new { e.WorkOrderId, e.ChangedAt }, "idx_wo_history_work_order");

            entity.Property(e => e.Id).HasColumnName("id");
            entity.Property(e => e.ChangedAt)
                .HasDefaultValueSql("now()")
                .HasColumnName("changed_at");
            entity.Property(e => e.ChangedBy).HasColumnName("changed_by");
            entity.Property(e => e.Comment).HasColumnName("comment");
            entity.Property(e => e.NewStatus).HasColumnName("new_status");
            entity.Property(e => e.OldStatus).HasColumnName("old_status");
            entity.Property(e => e.WorkOrderId).HasColumnName("work_order_id");

            entity.HasOne(d => d.ChangedByNavigation).WithMany(p => p.WorkOrderStatusHistories)
                .HasForeignKey(d => d.ChangedBy)
                .OnDelete(DeleteBehavior.SetNull)
                .HasConstraintName("fk_wo_history_changed_by");

            entity.HasOne(d => d.WorkOrder).WithMany(p => p.WorkOrderStatusHistories)
                .HasForeignKey(d => d.WorkOrderId)
                .HasConstraintName("fk_wo_history_work_order");
        });

        modelBuilder.Entity<Workshop>(entity =>
        {
            entity.HasKey(e => e.Id).HasName("workshops_pkey");

            entity.ToTable("workshops", tb => tb.HasComment("Производственные цеха предприятия (справочник)"));

            entity.HasIndex(e => e.Code, "uq_workshops_code").IsUnique();

            entity.HasIndex(e => e.Name, "uq_workshops_name").IsUnique();

            entity.Property(e => e.Id)
                .HasDefaultValueSql("gen_random_uuid()")
                .HasColumnName("id");
            entity.Property(e => e.Code)
                .HasMaxLength(20)
                .HasColumnName("code");
            entity.Property(e => e.CreatedAt)
                .HasDefaultValueSql("now()")
                .HasColumnName("created_at");
            entity.Property(e => e.Description).HasColumnName("description");
            entity.Property(e => e.Name).HasColumnName("name");
        });
        modelBuilder.HasSequence("work_order_number_seq");

        OnModelCreatingPartial(modelBuilder);
    }

    partial void OnModelCreatingPartial(ModelBuilder modelBuilder);
}
